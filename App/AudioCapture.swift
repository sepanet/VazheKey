import AVFoundation
import Foundation
import WhisperKit

// The app owns the microphone. No audio sample ever goes into the App Group.
// A closed gate drops the buffer before any file write, including during standby.
private final class RecordingGate: @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var feed: LiveFeed?
    private var frames: AVAudioFramePosition = 0
    private var paused = true
    private var broken = false
    private var rate: Double = 1

    func open(_ destination: URL, format: AVAudioFormat, feed: LiveFeed?) throws {
        let next = try AVAudioFile(
            forWriting: destination, settings: format.settings,
            commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        lock.lock()
        defer { lock.unlock() }
        file = next
        self.feed = feed
        frames = 0
        paused = false
        broken = false
        rate = format.sampleRate
    }

    func receive(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard !paused, !broken, let file, Double(frames) < 300 * rate else { return }
        do {
            try file.write(from: buffer)
            feed?.append(buffer)
            frames += AVAudioFramePosition(buffer.frameLength)
        } catch { broken = true }
    }

    func status() -> (seconds: Int, failed: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (Int(Double(frames) / rate), broken)
    }

    func pause(_ value: Bool) {
        lock.lock()
        paused = value
        lock.unlock()
    }

    func close() {
        lock.lock()
        file = nil
        feed?.finish()
        feed = nil
        paused = true
        lock.unlock()
    }
}

final class AudioCapture {
    private var engine: AVAudioEngine?
    private let gate = RecordingGate()
    var running: Bool { engine?.isRunning == true }
    var duration: Int { gate.status().seconds }
    var failed: Bool { gate.status().failed }

    func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord, mode: .default, options: [.allowBluetooth, .defaultToSpeaker, .mixWithOthers])
        try session.setActive(true)
        let audio = AVAudioEngine()
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw SpeechFailure.audio }
        engine = audio
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [gate] buffer, _ in
            gate.receive(buffer)
        }
        audio.prepare()
        try audio.start()
    }

    func begin(_ file: URL, live: Bool) throws -> LiveFeed? {
        guard let engine, engine.isRunning else { throw SpeechFailure.audio }
        let format = engine.inputNode.outputFormat(forBus: 0)
        let feed = live ? try LiveFeed(format) : nil
        try gate.open(file, format: format, feed: feed)
        return feed
    }
    func pause(_ value: Bool) { gate.pause(value) }
    func end() { gate.close() }
    func deactivate() {
        end()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

enum SpeechUpload {
    static func send(file: URL, server: SpeechServer, language: String) async throws -> String {
        let samples = try AudioProcessor.loadAudioAsFloatArray(fromPath: file.path)
        try Task.checkCancellation()
        let request = try SpeechAPI.request(
            server: server, key: Vault.key(server.id), language: language, samples: samples)
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 120
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { throw SpeechFailure.http(status) }
        var result = Data()
        for try await byte in bytes {
            guard result.count < 512_000 else { throw SpeechFailure.response }
            result.append(byte)
        }
        return try SpeechAPI.transcript(result, status: status)
    }
}
