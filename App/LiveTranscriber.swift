import AVFoundation
import Foundation

// Only receives buffers passed by RecordingGate during an explicit live recording.
// Convert in order, never block the audio tap on the network.
final class LiveFeed: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let output: AVAudioFormat
    private let pipe: AsyncThrowingStream<Data, Error>.Continuation
    let chunks: AsyncThrowingStream<Data, Error>

    init(_ input: AVAudioFormat) throws {
        guard
            let output = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: 24000, channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: input, to: output)
        else { throw SpeechFailure.audio }
        self.output = output
        self.converter = converter
        let pair = AsyncThrowingStream<Data, Error>.makeStream(bufferingPolicy: .bufferingOldest(384))
        pipe = pair.continuation
        chunks = pair.stream
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 24000 / buffer.format.sampleRate)) + 128
        guard let pcm = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else {
            pipe.finish(throwing: SpeechFailure.audio)
            return
        }
        var error: NSError?
        var used = false
        let state = converter.convert(to: pcm, error: &error) { _, flag in
            if used {
                flag.pointee = .noDataNow
                return nil
            }
            used = true
            flag.pointee = .haveData
            return buffer
        }
        guard state != .error, let samples = pcm.int16ChannelData else {
            pipe.finish(throwing: SpeechFailure.audio)
            return
        }
        if pcm.frameLength > 0, case .dropped = pipe.yield(Data(bytes: samples[0], count: Int(pcm.frameLength) * 2)) {
            pipe.finish(throwing: URLError(.timedOut))
        }
    }

    func finish() { pipe.finish() }
}

enum LiveTranscriber {
    private static func upload(_ chunks: AsyncThrowingStream<Data, Error>, to socket: URLSessionWebSocketTask)
        async throws
    {
        do {
            var bytes = 0
            for try await chunk in chunks {
                try Task.checkCancellation()
                let base64 = chunk.base64EncodedString()
                try await socket.send(.string("{\"type\":\"input_audio_buffer.append\",\"audio\":\"\(base64)\"}"))
                bytes += chunk.count
            }
            guard bytes >= 4800 else { throw SpeechFailure.audio }
            try Task.checkCancellation()
            try await socket.send(.string("{\"type\":\"input_audio_buffer.commit\"}"))
        } catch {
            socket.cancel(with: .goingAway, reason: nil)
            throw error
        }
    }

    static func run(
        feed: LiveFeed, server: SpeechServer, language: String,
        preview: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> String {
        let setup = try LiveSpeech.settings(server: server, language: language)
        let key = try Vault.key(server.id)
        guard !key.isEmpty else { throw SpeechFailure.invalid }
        var request = URLRequest(url: URL(string: "wss://api.openai.com/v1/realtime?intent=transcription")!)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 660
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        let socket = session.webSocketTask(with: request)
        socket.maximumMessageSize = 512_000
        defer { session.invalidateAndCancel() }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            socket.resume()
            var state = LiveSpeech.Transcript()
            var sender: Task<Void, Error>?
            defer {
                sender?.cancel()
                socket.cancel(with: .normalClosure, reason: nil)
            }
            try await socket.send(.string(setup))
            while !Task.isCancelled {
                let frame = try await socket.receive()
                let data: Data
                switch frame {
                case .data(let value): data = value
                case .string(let value): data = Data(value.utf8)
                @unknown default: throw SpeechFailure.response
                }
                let previous = state.text
                try state.receive(data)
                if state.ready, sender == nil {
                    sender = Task { try await upload(feed.chunks, to: socket) }
                }
                if previous != state.text { await preview(state.text) }
                if let final = state.final {
                    try await sender?.value
                    return final
                }
            }
            throw CancellationError()
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
        }
    }
}
