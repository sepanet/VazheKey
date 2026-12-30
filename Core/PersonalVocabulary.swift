import Foundation

/// Only a contiguous run of individual Persian key presses may teach the
/// keyboard. Host context verifies continuity, never supplies training text.
struct TypingRun {
    private var document: UUID?
    private var verified = ""
    private var current = ""
    private var recent = [String]()

    static func valid(_ word: String) -> Bool {
        guard (1...28).contains(word.count), word.first?.isLetter == true else { return false }
        return word.unicodeScalars.allSatisfy {
            $0.value == 0x200c || ((0x621...0x6ff).contains($0.value) && CharacterSet.letters.contains($0))
        }
    }

    mutating func key(_ key: String, before: String?, document id: UUID, allowed: Bool) -> [String] {
        guard allowed, let before, key.count == 1 else {
            self = TypingRun()
            return []
        }
        if document != id || !before.hasSuffix(verified) {
            self = TypingRun()
            document = id
        }
        if key == " " || key == "\n" || "،؟؛.!".contains(key) {
            guard Self.valid(current) else {
                self = TypingRun()
                return []
            }
            recent.append(current)
            recent = Array(recent.suffix(8))
            let completed = recent
            if key == " " {
                verified = current + " "
                current = ""
            } else {
                self = TypingRun()
            }
            return completed
        }
        guard !current.isEmpty || before.isEmpty || before.last?.isWhitespace == true,
            Self.valid(current + key)
        else {
            self = TypingRun()
            return []
        }
        current += key
        verified = current
        return []
    }
}

/// Confirmed aggregate counts only. Unconfirmed hashes stay in RAM and
/// disappear on termination. No timeline of text or document identifiers.
struct PersonalVocabulary: Codable {
    struct Choice: Codable {
        let text: String
        var hits: Int
    }
    private var words = [String: [Choice]]()
    private var continuations = [String: [Choice]]()
    private var firstSeen = Set<Int>()
    private var earlier = Set<Int>()
    private enum CodingKeys: String, CodingKey { case words, continuations }

    var wordCount: Int { words.values.reduce(0) { $0 + $1.count } }
    var phraseCount: Int { continuations.values.reduce(0) { $0 + $1.count } }

    private mutating func repeatSeen(_ key: String) -> Bool {
        let value = key.hashValue
        if firstSeen.count >= 4096 {
            earlier = firstSeen
            firstSeen.removeAll(keepingCapacity: true)
        }
        return !firstSeen.insert(value).inserted || earlier.contains(value)
    }

    private static func update(
        _ table: inout [String: [Choice]], key: String, text: String,
        repeated: Bool, limit: Int
    ) -> Bool {
        var bucket = table[key] ?? []
        let position = bucket.firstIndex { $0.text == text }
        guard repeated || position != nil else { return false }
        if let position {
            var value = bucket.remove(at: position)
            value.hits = min(10000, value.hits + 1)
            bucket.insert(value, at: 0)
        } else {
            if bucket.isEmpty, table.count >= 256 {
                // Bounded eviction only on admission of a new trigger.
                if let victim = table.min(by: { ($0.value.first?.hits ?? 0) < ($1.value.first?.hits ?? 0) }) {
                    table.removeValue(forKey: victim.key)
                }
            }
            bucket.insert(Choice(text: text, hits: 2), at: 0)
        }
        bucket.sort { a, b in
            if a.hits != b.hits { return a.hits > b.hits }
            return a.text.count > b.text.count
        }
        table[key] = Array(bucket.prefix(limit))
        return true
    }

    @discardableResult
    mutating func record(_ run: [String]) -> Bool {
        guard let last = run.last, !run.isEmpty, run.count <= 8, run.allSatisfy(TypingRun.valid) else { return false }
        var changed = false
        if last.count >= 3 {
            let repeated = repeatSeen(last)
            changed = Self.update(&words, key: String(last.prefix(1)), text: last, repeated: repeated, limit: 32)
        }
        for start in run.indices.dropLast() {
            let full = run[start...].joined(separator: " ")
            guard full.count <= 90 else { continue }
            let repeated = repeatSeen(full)
            let tail = run[(start + 1)...].joined(separator: " ")
            changed = Self.update(&continuations, key: run[start], text: tail, repeated: repeated, limit: 4) || changed
        }
        return changed
    }

    func phrases(after word: String) -> [String] { continuations[word]?.map(\.text) ?? [] }
    func contains(_ word: String) -> Bool {
        words[String(word.prefix(1))]?.contains { $0.text == word } ?? false
    }
    func matches(_ prefix: String) -> [String] {
        guard !prefix.isEmpty else { return [] }
        return (words[String(prefix.prefix(1))] ?? []).compactMap {
            $0.text != prefix && $0.text.hasPrefix(prefix) ? $0.text : nil
        }
    }
    func glideWords(from point: CGPoint, grid: GlideGrid) -> [String] {
        var result = [String]()
        for (c, p) in grid.positions where Glide.distance(p, point) < 0.85 {
            if let bucket = words[String(c)] { result += bucket.map(\.text) }
        }
        return result
    }
}

struct PhraseBook {
    private var entries = [String: [String]]()
    init(_ lines: String = "") {
        for line in lines.split(whereSeparator: \.isNewline).prefix(250) {
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2, line.count <= 120 else { continue }
            let key = String(parts[0])
            let tail = parts[1].trimmingCharacters(in: .whitespaces)
            guard !tail.isEmpty, entries[key, default: []].count < 3 else { continue }
            entries[key, default: []].append(tail)
        }
    }

    func options(after word: String, memory: PersonalVocabulary, fallback: [String]) -> [String] {
        var result = [String]()
        let learned = memory.phrases(after: word)
        for option in (entries[word] ?? []) + learned + fallback {
            guard !result.contains(where: { $0 == option || $0.hasPrefix(option + " ") }) else { continue }
            result.append(option)
            if result.count == 3 { break }
        }
        return result
    }
}
