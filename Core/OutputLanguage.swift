import Foundation

struct OutputLanguage: Identifiable, Hashable {
    let id: String
    let name: String
    let english: String
    let native: String

    static let original = OutputLanguage(id: "", name: "زبان اصلی", english: "Original", native: "")
    var instructionName: String { id.isEmpty ? "" : english }
    var section: String { String(english.prefix(1)).uppercased() }

    static let system: [OutputLanguage] = {
        let fa = Locale(identifier: "fa")
        let en = Locale(identifier: "en")
        var codes = Set(Locale.LanguageCode.isoLanguageCodes.map(\.identifier))
        codes.formUnion(["fa", "en", "ar", "de", "prs", "ckb", "yue", "zh-Hant", "zh-Hans", "pt-BR", "pt-PT"])
        codes.subtract(["und", "zxx", "mul", "mis", "root"])
        var result = [OutputLanguage]()
        for code in codes {
            let custom: [String: (String, String)] = [
                "prs": ("دری", "Dari"), "ckb": ("کردی سورانی", "Central Kurdish"),
                "zh-Hant": ("چینی سنتی", "Traditional Chinese"), "zh-Hans": ("چینی ساده", "Simplified Chinese"),
                "pt-BR": ("پرتغالی برزیل", "Brazilian Portuguese"), "pt-PT": ("پرتغالی اروپا", "European Portuguese"),
            ]
            guard let english = custom[code]?.1 ?? en.localizedString(forLanguageCode: code), english != code else {
                continue
            }
            let display = custom[code]?.0 ?? fa.localizedString(forLanguageCode: code) ?? english
            let native = Locale(identifier: code).localizedString(forLanguageCode: code) ?? english
            result.append(
                OutputLanguage(id: code, name: display == code ? english : display, english: english, native: native))
        }
        return result.sorted { $0.english < $1.english }
    }()

    static func catalog(_ languages: [Language]) -> [OutputLanguage] {
        let extra = languages.filter { item in !system.contains { $0.id == item.id } }
        if extra.isEmpty { return system }
        return (system + extra.map { OutputLanguage(id: $0.id, name: $0.name, english: $0.name, native: $0.name) })
            .sorted { $0.english < $1.english }
    }

    private static func folded(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
            .replacingOccurrences(of: "ي", with: "ی").replacingOccurrences(of: "ك", with: "ک")
            .replacingOccurrences(of: "‌", with: "")
    }

    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        return Self.folded("\(id) \(name) \(english) \(native)").contains(Self.folded(query))
    }
}

struct WritingPreferences: Codable, Equatable {
    var language = ""
    var pins = [String]()
    var recent = [String]()
    var style = TranslationOptions()
    var engineID: String?
    var defaultID: String?
    var saved = Date.distantPast

    mutating func choose(_ code: String) {
        language = code
        guard !code.isEmpty else { return }
        recent.removeAll { $0 == code }
        recent.insert(code, at: 0)
        recent = Array(recent.prefix(5))
    }

    mutating func pin(_ code: String) {
        guard !code.isEmpty else { return }
        if pins.contains(code) { pins.removeAll { $0 == code } } else { pins.insert(code, at: 0) }
    }

    func groups(_ catalog: [OutputLanguage], search: String) -> [(title: String, languages: [OutputLanguage])] {
        let items = catalog.filter { $0.matches(search) }
        var result = [(String, [OutputLanguage])]()
        var used = Set<String>()
        func add(_ name: String, _ codes: [String]) {
            let found = codes.compactMap { code -> OutputLanguage? in
                guard !used.contains(code), let item = items.first(where: { $0.id == code }) else { return nil }
                used.insert(code)
                return item
            }
            if !found.isEmpty { result.append((name, found)) }
        }
        add("سنجاق‌شده", pins)
        add("اخیر", [language] + recent)
        if search.isEmpty { add("پیشنهادی", ["fa", "de", "en", "tr", "es", "ar", "fr"]) }
        let grouped = Dictionary(grouping: items.filter { !used.contains($0.id) }, by: \.section)
        for key in grouped.keys.sorted() { result.append((key, grouped[key] ?? [])) }
        return result
    }
}
