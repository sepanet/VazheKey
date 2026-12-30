import Foundation

struct Language: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let rtl: Bool
    let rows: [String]
    var locale: Locale { Locale(identifier: id) }

    static let persian = Language(
        id: "fa", name: "فارسی", rtl: true,
        rows: ["ضصثقفغعهخحجچ", "شسیبلاتنمکگ", "ظطزرذدپوژآ"])
    static let english = Language(
        id: "en", name: "English", rtl: false,
        rows: ["qwertyuiop", "asdfghjkl", "zxcvbnm"])
    static let presets: [Language] = [
        persian, english,
        Language(id: "ar", name: "العربية", rtl: true, rows: ["ضصثقفغعهخحج", "شسيبلاتنمكط", "ئءؤرىةوزظذد"]),
        Language(id: "fr", name: "Français", rtl: false, rows: ["azertyuiop", "qsdfghjklm", "wxcvbn"]),
        Language(id: "de", name: "Deutsch", rtl: false, rows: ["qwertzuiopü", "asdfghjklöä", "yxcvbnmß"]),
        Language(id: "es", name: "Español", rtl: false, rows: ["qwertyuiop", "asdfghjklñ", "zxcvbnm"]),
        Language(id: "tr", name: "Türkçe", rtl: false, rows: ["qwertyuıopğü", "asdfghjklşi", "zxcvbnmöç"]),
        Language(id: "ru", name: "Русский", rtl: false, rows: ["йцукенгшщзхъ", "фывапролджэ", "ячсмитьбюё"]),
    ]

    static func custom(code: String, name: String, rtl: Bool, rows: [String]) -> Language? {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = code.lowercased()
        guard id.range(of: "^[a-z]{2,3}(-[a-z]{2,4})?$", options: .regularExpression) != nil,
            !label.isEmpty, label.count <= 18, rows.count == 3,
            rows.allSatisfy({ (1...12).contains($0.count) && !$0.contains(where: { $0.isWhitespace }) })
        else { return nil }
        return Language(id: id, name: label, rtl: rtl, rows: rows)
    }
}

struct Preferences: Codable, Equatable {
    var persianLayout: PersianLayout?
    var swipeEnabled: Bool?
    var standbyMinutes: Int?
    var dictationAlerts: Bool?
    var layout: PersianLayout { persianLayout ?? .mobile }
    var swipe: Bool { swipeEnabled ?? true }
    var idleSeconds: Int { min(15, max(1, standbyMinutes ?? 3)) * 60 }
    var appearance: Appearance?
    var speechServers: [SpeechServer]?
    var activeSpeechID: String?
    var speechServer: SpeechServer? { speechServers?.first { $0.id == activeSpeechID } }
    var languages: [Language] = [.persian, .english]
    var suggestions = true
    var correction = false
    var directionMark = false
    var usePersianDigits = true
    var personalWords = ""
    var personalPhrases: String?
    var learningID: UUID?
    var engines: [Engine] = []
    var currentEngine = "rules"
    var engine: Engine { engines.first { $0.id == currentEngine } ?? (currentEngine == "apple" ? .apple : .rules) }
}

enum Writing {
    static func rtl(_ text: String, fallback: Bool) -> Bool {
        for scalar in text.unicodeScalars {
            if scalar.value == 0x200f { return true }
            if scalar.value == 0x200e { return false }
            if CharacterSet.letters.contains(scalar) {
                switch scalar.value {
                case 0x590...0x8ff, 0xfb1d...0xfdff, 0xfe70...0xfeff: return true
                default: return false
                }
            }
        }
        return fallback
    }

    // Only at a known paragraph boundary. A nil proxy context is not evidence of one.
    static func insertion(_ text: String, before: String?, rtl: Bool, enabled: Bool) -> String {
        guard enabled, rtl, let before, before.isEmpty || before.hasSuffix("\n"),
            !text.isEmpty, text != "\n", text.first != "\u{200f}", text.first != "\u{200e}",
            self.rtl(text, fallback: true)
        else { return text }
        return "\u{200f}" + text
    }

    static func token(_ before: String) -> String {
        let result = String(
            before.reversed().prefix(40).prefix { character in
                character.isLetter || character == "\u{200c}"
                    || character.unicodeScalars.contains { $0.value == 0x200c }
            }.reversed())
        return result.count == 40 ? "" : result
    }

    // Look only at the adjacent word on this line. Never cross punctuation.
    static func previousWord(_ before: String, token current: String) -> String {
        guard before.hasSuffix(current) else { return "" }
        var prefix = before.dropLast(current.count).suffix(64)
        guard prefix.last == " " || prefix.last == "\t" else { return "" }
        while prefix.last == " " || prefix.last == "\t" { prefix = prefix.dropLast() }
        return token(String(prefix))
    }

    static func normalize(_ text: String, persian: Bool) -> String {
        var value = text.replacingOccurrences(of: "[ \t]+([،؛؟!,.?])", with: "$1", options: .regularExpression)
        if persian {
            value = value.replacingOccurrences(of: "ي", with: "ی").replacingOccurrences(of: "ك", with: "ک")
                .replacingOccurrences(of: "((?:^|\\s)ن?می) +(?=[آ-ی])", with: "$1‌", options: .regularExpression)
        }
        return value
    }
}
