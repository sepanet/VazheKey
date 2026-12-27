import Foundation

struct TranslationOptions: Codable, Equatable {
    enum Register: String, CaseIterable, Codable {
        case original = "مثل متن"
        case formal = "رسمی"
        case informal = "خودمانی"
    }
    enum Tone: String, CaseIterable, Codable {
        case original = "اصلی"
        case neutral = "خنثی"
        case serious = "جدی"
        case friendly = "دوستانه"
        case humorous = "شوخ‌طبع"
    }
    enum Length: String, CaseIterable, Codable {
        case original = "معمولی"
        case concise = "کوتاه"
        case expanded = "بلندتر"
    }
    var register = Register.original
    var tone = Tone.original
    var length = Length.original
    var localize = false

    func instruction(target: String, sameLanguage: Bool = false) -> String {
        var parts = ["Detect the input language silently, including mixed-language text."]
        if target.isEmpty {
            parts.append("Keep the original language.")
        } else if sameLanguage {
            parts.append(
                "This text is already in \(target). Edit it directly in \(target) without translating it or changing languages."
            )
        } else {
            parts.append(
                "Output language: \(target). If the input language differs, translate the meaning into \(target). If it is already in \(target), edit it directly without translating it again. Return only \(target) text."
            )
        }
        switch register {
        case .original: break
        case .formal: parts.append("Use formal forms of address and a professional register.")
        case .informal: parts.append("Use informal forms of address and conversational language.")
        }
        switch tone {
        case .original: break
        case .neutral: parts.append("Use an even, neutral tone.")
        case .serious: parts.append("Use a serious, direct tone.")
        case .friendly: parts.append("Use a warm, friendly tone.")
        case .humorous: parts.append("Use a playful, subtly humorous tone without inventing facts.")
        }
        switch length {
        case .original: break
        case .concise: parts.append("Use concise phrasing without losing essential details.")
        case .expanded: parts.append("Use fuller phrasing to clarify implied meaning without adding new claims.")
        }
        if localize {
            parts.append(
                "Localize idioms, greetings and cultural references to natural everyday usage in the target culture. Prioritize intent over literal wording and respect the chosen register."
            )
        }
        return parts.joined(separator: " ")
    }
}
