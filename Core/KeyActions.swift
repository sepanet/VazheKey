import Foundation

enum KeyAlternates {
    private static let forms: [String: String] = [
        "ا": "آأإٱ", "و": "ؤ", "ی": "ئيى", "ي": "ئىی", "ه": "ۀة", "ز": "ژ", "ک": "ك", "ك": "ک",
        "ة": "ه", "ب": "پ", "ج": "چ", "ت": "ة", "د": "ذ",
        "a": "áàâäãåæ", "e": "éèêë", "i": "íìîï", "o": "óòôöõø", "u": "úùûü",
        "s": "ßş", "n": "ñ", "c": "ç", "y": "ýÿ", "g": "ğ", "l": "ł", "z": "ž",
        "е": "ё", "ь": "ъ",
    ]

    static func choices(for key: String, row: Int, index: Int, language: String, persianDigits: Bool) -> [String] {
        var items = [String]()
        if row == 0 && (0..<10).contains(index) && ["fa", "en"].contains(language) {
            items.append(String(Array(language == "fa" && persianDigits ? "۱۲۳۴۵۶۷۸۹۰" : "1234567890")[index]))
        }
        for value in (forms[key] ?? "").map(String.init) where value != key && !items.contains(value) {
            items.append(value)
        }
        return items
    }
}

// Keep the first alternative above the original key.
// At the trailing edge the strip grows to the left instead of being clipped.
struct AlternateStrip {
    let labels: [String]
    let center: CGPoint
    let left: CGFloat
    let slot: CGFloat
    let defaultIndex: Int
    var width: CGFloat { slot * CGFloat(labels.count) }

    init(values: [String], keyCenter: CGPoint, width: CGFloat) {
        let count = max(1, values.count)
        let size = min(43, max(1, width - 8) / CGFloat(count))
        let available = max(0, width - size * CGFloat(count))
        let preferred = min(count - 1, max(0, Int((keyCenter.x / size - 0.5).rounded())))
        let start = min(preferred, max(0, Int(ceil((keyCenter.x + size * (CGFloat(count) - 0.5) - width) / size))))
        let aligned = min(available, max(0, keyCenter.x - (CGFloat(start) + 0.5) * size))
        slot = size
        center = keyCenter
        left = aligned
        defaultIndex = start
        var arr = values
        if start > 0 { arr.insert(arr.removeFirst(), at: start) }
        labels = arr
    }

    func selection(at point: CGPoint, height: CGFloat) -> Int? {
        guard !labels.isEmpty, point.y <= center.y + height * 0.83, point.y >= center.y - height / 2 - 76,
            point.x >= left - 18, point.x <= left + width + 18
        else { return nil }
        if abs(point.x - center.x) < slot * 0.38 { return defaultIndex }
        return max(0, min(labels.count - 1, Int((point.x - left) / slot)))
    }
}

struct SpaceInteraction {
    enum Mode { case tap, slide, cursor }
    private(set) var mode: Mode = .tap
    private(set) var offset = 0
    mutating func hold() {
        if mode == .tap { mode = .cursor }
    }
    mutating func move(x: CGFloat, y: CGFloat) {
        guard mode != .cursor else { return }
        if abs(x) > 10 || abs(y) > 13 { mode = .slide }
        offset = abs(x) >= 30 && abs(x) > abs(y) * 1.3 ? (x < 0 ? 1 : -1) : 0
    }

    static func language(in items: [Language], current: Language, offset: Int) -> Language? {
        guard !items.isEmpty else { return nil }
        guard let i = items.firstIndex(where: { $0.id == current.id }) else { return items.first }
        return items[(i + offset % items.count + items.count) % items.count]
    }
}
