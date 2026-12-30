import Foundation

/// Compact index produced by scripts/build_persian_db.py. Only decode words
/// selected for display. In particular, do not build a Swift Set of every form.
struct PersianDatabase {
    struct Entry {
        let word: String
        let strength: Int
    }
    private let data: Data
    let size: Int
    private let index: Int
    private let phrases: Range<Int>
    private let buckets: [Int: Range<Int>]
    private let records: Int

    static let bundled: PersianDatabase? = {
        guard let file = Bundle.main.url(forResource: "fa-vazhe", withExtension: "vkd"),
            let data = try? Data(contentsOf: file, options: .mappedIfSafe)
        else { return nil }
        return PersianDatabase(data)
    }()

    private static func uint(_ bytes: UnsafeRawBufferPointer, _ offset: Int) -> Int {
        Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
    }

    init?(_ data: Data) {
        guard data.count >= 24, data.prefix(4).elementsEqual("VKP3".utf8) else { return nil }
        let (count, chat, expressions, glide) = data.withUnsafeBytes {
            (Self.uint($0, 4), Self.uint($0, 8), Self.uint($0, 12), Self.uint($0, 16))
        }
        let end = 20 + chat + expressions
        let start = end + glide
        let base = start + (count + 1) * 4
        guard count > 0, base < data.count,
            data.withUnsafeBytes({ Self.uint($0, base - 4) }) == data.count - base
        else { return nil }
        var groups: [Int: Range<Int>] = [:]
        var cursor = end
        let valid = data.withUnsafeBytes { bytes in
            while cursor < start {
                guard start - cursor >= 8 else { return false }
                let key = Self.uint(bytes, cursor)
                let n = Self.uint(bytes, cursor + 4)
                cursor += 8
                guard n <= (start - cursor) / 10 else { return false }
                groups[key] = cursor..<(cursor + 10 * n)
                cursor += 10 * n
            }
            return true
        }
        guard valid else { return nil }
        buckets = groups
        phrases = (20 + chat)..<end
        self.data = data
        size = count
        index = start
        records = base
    }

    var chatPairs: String { String(decoding: data.dropFirst(20).prefix(phrases.lowerBound - 20), as: UTF8.self) }

    var expressions: String {
        String(decoding: data.dropFirst(phrases.lowerBound).prefix(phrases.count), as: UTF8.self)
    }

    func swipeWords(from: Character, to: Character, length: CGFloat, sample: [CGPoint]?) -> [Entry] {
        guard let a = from.unicodeScalars.first, let b = to.unicodeScalars.first,
            let group = buckets[Int(a.value) | (Int(b.value) << 16)]
        else { return [] }
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [Entry] in
            var matches = [Entry]()
            for offset in stride(from: group.lowerBound, to: group.upperBound, by: 10) {
                if let sample, sample.count == 24 {
                    let units = UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: offset + 4, as: UInt16.self))
                    let estimated = CGFloat(units) / 10
                    guard estimated >= length * 0.62, estimated <= length * 1.65 else { continue }
                    // Coarse path check for the mobile layout only. Decode
                    // the full spelling and score surviving paths in Glide.
                    var error: CGFloat = 0
                    for (n, position) in [5, 9, 14, 18].enumerated() {
                        let encoded: UInt8 = bytes[offset + 6 + n]
                        let x: CGFloat = CGFloat(encoded) * 0.05 + 0.5
                        let delta = x - sample[position].x
                        error += delta * delta
                    }
                    guard error < 9 else { continue }
                }
                let i = Self.uint(bytes, offset)
                guard i < size, let row = record(bytes, i) else { continue }
                matches.append(entry(bytes, row))
            }
            return matches
        }
    }

    // Offsets are relative to the record area. Each record contains a
    // ranking byte, a 32-bit joiner mask, and a normalized UTF-8 search key.
    private func record(_ bytes: UnsafeRawBufferPointer, _ i: Int) -> Range<Int>? {
        let start = records + Self.uint(bytes, index + i * 4)
        let end = records + Self.uint(bytes, index + (i + 1) * 4)
        guard start + 5 < end, end <= bytes.count else { return nil }
        return start..<end
    }

    private func entry(_ bytes: UnsafeRawBufferPointer, _ range: Range<Int>) -> Entry {
        let offset = range.lowerBound
        let mask = Self.uint(bytes, offset + 1)
        var word = String(decoding: bytes[(offset + 5)..<range.upperBound], as: UTF8.self)
        if mask != 0 {
            var value = ""
            for (i, c) in word.unicodeScalars.enumerated() {
                if mask & (1 << i) != 0 { value += "\u{200c}" }
                value.unicodeScalars.append(c)
            }
            word = value
        }
        return Entry(word: word, strength: Int(bytes[offset]))
    }

    private func search(_ word: String, prefix: Bool) -> [Entry] {
        var key = word.utf8.contains(0xe2) ? word.replacingOccurrences(of: "\u{200c}", with: "") : word
        guard key.utf8.count >= (prefix ? 6 : 4), key.utf8.count <= 60 else { return [] }
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [Entry] in
            key.withUTF8 { query in
                func compare(_ range: Range<Int>) -> Int {
                    let length = range.count - 5
                    let result = memcmp(
                        bytes.baseAddress! + range.lowerBound + 5, query.baseAddress!, min(length, query.count))
                    if result != 0 { return Int(result) }
                    return prefix && length >= query.count ? 0 : length - query.count
                }
                var lo = 0
                var hi = size
                while lo < hi {
                    let mid = (lo + hi) / 2
                    guard let row = record(bytes, mid) else { return [] }
                    if compare(row) < 0 { lo = mid + 1 } else { hi = mid }
                }
                var best: [Range<Int>] = []
                for i in lo..<min(size, lo + (prefix ? 4096 : 1)) {
                    guard let row = record(bytes, i), compare(row) == 0 else { break }
                    if !prefix { return [entry(bytes, row)] }
                    if row.count == query.count + 5 { continue }
                    let priority = bytes[row.lowerBound]
                    if priority == 0 && query.count < 8 { continue }
                    if best.count == 3, priority <= bytes[best[2].lowerBound] { continue }
                    let pos = best.firstIndex { bytes[$0.lowerBound] < priority } ?? best.count
                    best.insert(row, at: pos)
                    if best.count > 3 { best.removeLast() }
                }
                return best.map { entry(bytes, $0) }
            }
        }
    }

    func lookup(_ word: String) -> Entry? { search(word, prefix: false).first }
    func completions(_ word: String) -> [String] { search(word, prefix: true).map(\.word) }
}
