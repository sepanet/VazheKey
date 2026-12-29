import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum KeyboardTheme: String, Codable, CaseIterable {
    case automatic, light, dark, midnight
    var name: String {
        switch self {
        case .automatic: return "هماهنگ با گوشی"
        case .light: return "روشن"
        case .dark: return "تیره"
        case .midnight: return "سرمه‌ای"
        }
    }
}

struct Appearance: Equatable, Codable {
    var height = 272
    var theme = KeyboardTheme.automatic
    func points(landscape: Bool) -> Int {
        let clamped = min(320, max(216, height))
        return landscape ? min(226, max(170, clamped * 3 / 4)) : clamped
    }
}

struct SpeechServer: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var name: String
    var endpoint: String
    var model: String
    var context: String?
    var destination: URL? {
        let address = Engine(id: id, name: name, kind: .chat, endpoint: endpoint).destination
        guard let address, !model.isEmpty, model.utf8.count <= 160,
            model.allSatisfy({ !$0.isWhitespace && !$0.isNewline })
        else { return nil }
        return address
    }
}

enum SpeechFailure: LocalizedError {
    case invalid, audio, response
    case http(Int)
    var errorDescription: String? {
        switch self {
        case .invalid: return "نشانی امن، مدل و کلید سرویس گفتار را بررسی کنید."
        case .audio: return "صدای کافی ضبط نشد. دوباره ضبط کنید."
        case .response: return "پاسخ سرویس متن قابل استفاده نداشت."
        case .http(401), .http(403): return "کلید یا مجوز سرویس گفتار معتبر نیست."
        case .http(429): return "سقف مصرف سرویس پر شده. اعتبار حساب یا محدودیت درخواست را بررسی کنید."
        case .http(let code): return "خطای سرویس گفتار (\(code)). نشانی، مدل و مدت صدا را بررسی کنید."
        }
    }
}

enum SpeechAPI {
    static func validLanguage(_ language: String) -> Bool {
        language == "auto" || language.range(of: "^[a-z]{2,3}$", options: .regularExpression) != nil
    }

    // Mono signed 16-bit PCM, 16 kHz. A five-minute recording is under 10 MB.
    static func wav(_ samples: [Float]) throws -> Data {
        guard (1600...4_900_000).contains(samples.count) else { throw SpeechFailure.audio }
        var data = Data(capacity: 44 + samples.count * 2)
        func append<T: FixedWidthInteger>(_ number: T) {
            var value = number.littleEndian
            withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        }
        let bytes = UInt32(samples.count * 2)
        data.append(Data("RIFF".utf8))
        append(bytes + 36)
        data.append(Data("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(16000))
        append(UInt32(32000))
        append(UInt16(2))
        append(UInt16(16))
        data.append(Data("data".utf8))
        append(bytes)
        let pcm = samples.map { sample -> Int16 in
            guard sample.isFinite else { return 0 }
            return Int16((max(-1, min(1, sample)) * 32767).rounded()).littleEndian
        }
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }

    static func request(server: SpeechServer, key: String, language: String, samples: [Float]) throws -> URLRequest {
        guard let url = server.destination, !key.contains(where: \.isNewline),
            validLanguage(language), !server.live
        else { throw SpeechFailure.invalid }
        let boundary = "VazheKey-" + UUID().uuidString
        var body = Data()
        func add(_ text: String) { body.append(Data(text.utf8)) }
        func field(_ name: String, _ value: String) {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }
        field("model", server.model)
        field("response_format", "json")
        if language != "auto" { field(server.modern ? "languages[]" : "language", language) }
        if let hint = server.contextHint { field("prompt", hint) }
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\n")
        add("Content-Type: audio/wav\r\n\r\n")
        body.append(try wav(samples))
        add("\r\n--\(boundary)--\r\n")
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        request.httpBody = body
        return request
    }

    static func transcript(_ data: Data, status: Int) throws -> String {
        guard (200...299).contains(status) else { throw SpeechFailure.http(status) }
        struct Response: Decodable { let text: String }
        guard data.count <= 512_000, let value = try? JSONDecoder().decode(Response.self, from: data),
            !value.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SpeechFailure.response }
        return value.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct MicCommand: Codable {
    enum Action: String, Codable { case record, pause, resume, finish, cancel, close, retry }
    let id: UUID
    let session: UUID
    let action: Action
    let issued: Date
    let revision: Int
}

struct MicStatus: Codable, Equatable {
    enum State: String, Codable { case ready, recording, paused, processing, result, failed }
    var session = UUID()
    var revision = 0
    var updated = Date()
    var state = State.ready
    var seconds = 0
    var host: String?
    var language = "fa"
    var message = ""
    var text = ""
    var secondsLeft = 180
    var liveSpeech = false

    func live(at now: Date) -> Bool {
        (0..<5).contains(now.timeIntervalSince(updated))
    }
    func accepts(_ command: MicCommand, at now: Date) -> Bool {
        guard command.session == session, command.revision == revision,
            (0..<4).contains(now.timeIntervalSince(command.issued)), live(at: now)
        else { return false }
        switch command.action {
        case .close: return true
        case .record: return state == .ready
        case .pause: return state == .recording
        case .resume: return state == .paused && seconds < 300
        case .finish: return state == .recording || state == .paused
        case .cancel: return state != .ready
        case .retry: return state == .failed
        }
    }
}

struct MicHeartbeat: Codable {
    let session: UUID
    let date: Date
    func isCurrent(for id: UUID, at now: Date) -> Bool {
        id == session && (0..<5).contains(now.timeIntervalSince(date))
    }
}

// A second microphone tap must not close a pending request, discard a
// transcript or send recorded audio. Upload still requires an explicit finish.
enum MicTap: Equatable {
    case needAccess, protected, requestApp, wait, record, resume, showControls

    static func route(full: Bool, secure: Bool, status: MicStatus?, pending: Bool, now: Date) -> Self {
        guard !secure else { return .protected }
        guard full else { return .needAccess }
        guard !pending else { return .wait }
        guard let status, status.live(at: now) else { return .requestApp }
        switch status.state {
        case .ready: return .record
        case .paused where status.seconds < 300: return .resume
        default: return .showControls
        }
    }
}

struct MicFeedback: Codable {
    var issued = Date()
    let request: UUID
    let message: String
}
