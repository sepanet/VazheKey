import Foundation

/// Counts from the training split only. All lookups are local; no session history.
struct PersianContext {
    struct Follower {
        let word: String
        let count: Int
    }
    private var counts: [String: Int] = [:]
    private var pairs: [String: [Follower]] = [:]
    private var initials: [Character: [String]] = [:]
    private var joined: [String: String] = [:]

    private(set) var expressions: [String: [String]] = [:]
    let database: PersianDatabase?

    static let bundled: PersianContext = {
        guard let file = Bundle.main.url(forResource: "fa-context", withExtension: "tsv"),
            let table = try? String(contentsOf: file, encoding: .utf8)
        else { return PersianContext(database: .bundled) }
        return PersianContext(table, database: .bundled)
    }()

    init(_ table: String = "", database: PersianDatabase? = nil) {
        self.database = database
        guard !table.isEmpty || database != nil else { return }
        counts.reserveCapacity(33000)
        // Lines are in descending frequency order. Followers are sorted independently per row.
        for line in table.split(separator: "\n") {
            let fields = line.split(separator: "\t")
            guard fields.count >= 2, fields.count.isMultiple(of: 2), let n = Int(fields[1]), n > 0 else { continue }
            let word = String(fields[0])
            counts[word] = n
            if n > 1, let first = word.first {
                initials[first, default: []].append(word)
                if word.unicodeScalars.contains("\u{200c}") {
                    let key = word.replacingOccurrences(of: "\u{200c}", with: "")
                    if joined[key] == nil { joined[key] = word } else if joined[key] != word { joined[key] = "" }
                }
            }
            if fields.count > 2 {
                var following: [Follower] = []
                for i in stride(from: 2, to: fields.count, by: 2) {
                    if let pairCount = Int(fields[i + 1]), pairCount >= 2 {
                        following.append(Follower(word: String(fields[i]), count: pairCount))
                    }
                }
                pairs[word] = following
            }
        }
        if let database {
            for line in database.expressions.split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 1)
                if parts.count == 2 { expressions[String(parts[0]), default: []].append(String(parts[1])) }
            }
            var chat: [String: [Follower]] = [:]
            for line in database.chatPairs.split(separator: "\n") {
                let row = line.split(separator: "\t")
                guard row.count == 3, let count = Int(row[2]), count >= 2 else { continue }
                chat[String(row[0]), default: []].append(Follower(word: String(row[1]), count: count))
            }
            for (word, spoken) in chat {
                let formal = pairs[word] ?? []
                let combined = Dictionary(grouping: formal + spoken, by: \.word)
                let ranked = combined.map { key, group in
                    Follower(word: key, count: group.reduce(0) { $0 + $1.count })
                }
                // Compensate for the much smaller conversational corpus for
                // ranking only. Retain true unweighted counts for corrections.
                let bonus = Dictionary(spoken.map { ($0.word, $0.count) }, uniquingKeysWith: max)
                pairs[word] = ranked.sorted { a, b in
                    let l = a.count + (bonus[a.word] ?? 0)
                    let r = b.count + (bonus[b.word] ?? 0)
                    return l == r ? a.word < b.word : l > r
                }
            }
        }
    }

    var isEmpty: Bool { counts.isEmpty }
    func count(_ word: String) -> Int { counts[word] ?? 0 }
    func following(_ word: String) -> [Follower] { pairs[word] ?? [] }
    func pair(_ first: String, _ second: String) -> Int {
        guard !first.isEmpty else { return 0 }
        return pairs[first]?.first(where: { $0.word == second })?.count ?? 0
    }
    func withJoiner(_ word: String) -> String? {
        guard let form = joined[word], !form.isEmpty else { return nil }
        return form
    }
    func completions(_ prefix: String) -> [String] {
        guard let first = prefix.first, let bucket = initials[first] else { return [] }
        return Array(bucket.lazy.filter { $0 != prefix && $0.hasPrefix(prefix) }.prefix(3))
    }
}
