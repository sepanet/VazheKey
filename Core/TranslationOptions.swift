import Foundation

struct TranslationOptions: Equatable {
    enum Register: String, CaseIterable {
        case original = "مثل متن"
        case formal = "رسمی"
        case informal = "خودمانی"
    }
    enum Tone: String, CaseIterable {
        case original = "اصلی"
        case neutral = "خنثی"
        case serious = "جدی"
        case friendly = "دوستانه"
        case humorous = "شوخ‌طبع"
    }
    enum Length: String, CaseIterable {
        case original = "معمولی"
        case concise = "کوتاه"
        case expanded = "بلندتر"
    }
    var register = Register.original
    var tone = Tone.original
    var length = Length.original
    var localize = false

    static func targets(languages: [Language]) -> [String] {
        var items = Language.presets.map(\.name)
        for name in languages.map(\.name) + [
            "Italiano", "Português", "中文", "日本語", "한국어", "हिन्दी", "اردو", "Nederlands",
            "Svenska", "Ελληνικά", "Polski", "Українська", "עברית", "دری", "کوردی", "Azərbaycan dili",
        ] where !items.contains(name) { items.append(name) }
        return items
    }

    func instruction(target: String) -> String {
        var parts = ["Translate to \(target)."]
        switch register {
        case .original: parts.append("Match the source level of formality.")
        case .formal: parts.append("Use formal forms of address and a professional register.")
        case .informal: parts.append("Use informal forms of address and conversational language.")
        }
        switch tone {
        case .original: parts.append("Match the original tone.")
        case .neutral: parts.append("Use an even, neutral tone.")
        case .serious: parts.append("Use a serious, direct tone.")
        case .friendly: parts.append("Use a warm, friendly tone.")
        case .humorous: parts.append("Use a playful, subtly humorous tone without inventing facts.")
        }
        switch length {
        case .original: parts.append("Keep a comparable length.")
        case .concise: parts.append("Use concise phrasing without losing essential details.")
        case .expanded: parts.append("Use fuller phrasing to clarify implied meaning without adding new claims.")
        }
        parts.append(
            localize
                ? "Localize idioms, greetings and cultural references to natural everyday usage in the target culture. Prioritize intent over literal wording and respect the chosen register."
                : "Stay close to the author's wording and imagery wherever idiomatic.")
        return parts.joined(separator: " ")
    }
}
