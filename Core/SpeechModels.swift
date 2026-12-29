import Foundation

struct SpeechChoice: Identifiable {
    let id: String
    let label: String
    let detail: String
}

extension SpeechServer {
    static let openAIURL = "https://api.openai.com/v1/audio/transcriptions"
    static let groqURL = "https://api.groq.com/openai/v1/audio/transcriptions"
    static let fileModel = "gpt-transcribe"
    static let liveModel = "gpt-live-transcribe"
    var openAI: Bool { endpoint == Self.openAIURL }
    var live: Bool { openAI && model == Self.liveModel }
    var modern: Bool { openAI && model == Self.fileModel }
    var choices: [SpeechChoice] {
        switch endpoint {
        case Self.openAIURL:
            return [
                SpeechChoice(
                    id: Self.fileModel, label: "ضبط و تبدیل • پیشنهادی برای فارسی",
                    detail: "پس از توقف و تأیید شما، کل ضبط یک‌جا فرستاده می‌شود."),
                SpeechChoice(
                    id: Self.liveModel, label: "تبدیل زنده • هم‌زمان با صحبت",
                    detail: "با لمس میکروفون، صدا از شروع ضبط به OpenAI فرستاده می‌شود. متن زنده قابل بازبینی است."),
                SpeechChoice(
                    id: "gpt-4o-transcribe", label: "مدل قبلی", detail: "مدل قدیمی OpenAI، در آستانهٔ توقف پشتیبانی."),
                SpeechChoice(
                    id: "gpt-4o-mini-transcribe", label: "مدل قبلی • سبک‌تر",
                    detail: "مدل قدیمی OpenAI، در آستانهٔ توقف پشتیبانی."),
            ]
        case Self.groqURL:
            return [
                SpeechChoice(
                    id: "whisper-large-v3", label: "دقت بالاتر", detail: "مدل چندزبانهٔ کامل برای تبدیل پس از ضبط."),
                SpeechChoice(
                    id: "whisper-large-v3-turbo", label: "تبدیل سریع‌تر", detail: "مدل سبک‌تر با تمرکز بر سرعت و هزینه."),
            ]
        default: return []
        }
    }

    var contextHint: String? {
        guard openAI || endpoint == Self.groqURL else { return nil }
        guard let hint = context?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty else { return nil }
        return String(hint.prefix(300))
    }
}

// One user tap may wake a recording only on a fresh foreground activation.
// A change of provider or recording mode invalidates the tap.
struct MicLaunch: Codable, Equatable {
    static let alertID = "VazheKey.dictation"
    static let lifetime: TimeInterval = 45
    let id: UUID
    let issued: Date
    let server: SpeechServer?
    init(server: SpeechServer?, now: Date = Date()) {
        id = UUID()
        issued = now
        self.server = server
    }
    func valid(for current: SpeechServer?, at now: Date) -> Bool {
        (0..<Self.lifetime).contains(now.timeIntervalSince(issued)) && server == current
    }
}

enum LiveSpeech {
    static func settings(server: SpeechServer, language: String) throws -> String {
        guard server.live, SpeechAPI.validLanguage(language) else { throw SpeechFailure.invalid }
        var model: [String: Any] = ["model": server.model, "delay": "medium"]
        if language != "auto" { model["languages"] = [language] }
        if let hint = server.contextHint { model["prompt"] = hint }
        let input: [String: Any] = [
            "format": ["type": "audio/pcm", "rate": 24000] as [String: Any],
            "transcription": model, "turn_detection": NSNull(),
        ]
        let session: [String: Any] = ["type": "transcription", "audio": ["input": input]]
        let json = try JSONSerialization.data(
            withJSONObject: ["type": "session.update", "session": session] as [String: Any])
        return String(decoding: json, as: UTF8.self)
    }

    // One socket carries a single manually committed utterance, including its pauses.
    struct Transcript {
        private(set) var ready = false
        private(set) var text = ""
        private(set) var final: String?
        private var item: String?
        private var committed = false
        private var completion: String?

        mutating func receive(_ data: Data) throws {
            guard data.count <= 512_000, let event = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let type = event["type"] as? String
            else { throw SpeechFailure.response }
            switch type {
            case "session.updated":
                guard let session = event["session"] as? [String: Any], session["type"] as? String == "transcription",
                    let audio = session["audio"] as? [String: Any], let input = audio["input"] as? [String: Any],
                    let model = input["transcription"] as? [String: Any],
                    model["model"] as? String == SpeechServer.liveModel
                else { throw SpeechFailure.invalid }
                ready = true
            case "error", "conversation.item.input_audio_transcription.failed":
                let error = event["error"] as? [String: Any]
                switch error?["code"] as? String {
                case "invalid_api_key": throw SpeechFailure.http(401)
                case "insufficient_quota", "rate_limit_exceeded": throw SpeechFailure.http(429)
                default: throw SpeechFailure.response
                }
            case "input_audio_buffer.committed", "conversation.item.input_audio_transcription.delta",
                "conversation.item.input_audio_transcription.completed":
                guard let id = event["item_id"] as? String, !id.isEmpty, item == nil || item == id else {
                    throw SpeechFailure.response
                }
                item = id
                if type == "input_audio_buffer.committed" {
                    committed = true
                } else if type.hasSuffix(".delta"), let delta = event["delta"] as? String {
                    guard text.utf8.count + delta.utf8.count <= 512_000 else { throw SpeechFailure.response }
                    text += delta
                } else if type.hasSuffix(".completed"), let value = event["transcript"] as? String {
                    completion = value.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if committed { final = completion }
            default: break
            }
        }
    }
}
