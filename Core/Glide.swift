import Foundation

enum PersianLayout: String, Codable, CaseIterable {
    case mobile, compact, standard, classic, heli
    var name: String {
        switch self {
        case .mobile: return "مانند Gboard"
        case .compact: return "کلیدهای پهن"
        case .heli: return "چیدمان قبلی • HeliBoard"
        case .standard: return "استاندارد فارسی"
        case .classic: return "کلاسیک VazheKey"
        }
    }
    var rows: [String] {
        switch self {
        case .mobile, .compact: return ["ضصقفغعهخحجچ", "شسیبلاتنمکگ", "ظطژزرذدپوث"]
        case .heli: return ["ضصثقفغعهخحج", "شسیبلاتنمکگ", "ظطژزرذدپوچ"]
        case .standard: return ["ضصثقفغعهخحجچ", "شسیبلاتنمکگ", "ظطزرذدپوژ"]
        case .classic: return Language.persian.rows
        }
    }
    var fullRows: Bool { self == .mobile || self == .compact || self == .heli }
}

// The same geometry drives rendering and recognition. Coordinates use key widths
// and row heights so paths remain comparable on different screen sizes.
struct GlideGrid {
    let rows: [String]
    let hasShift: Bool
    var positions: [Character: CGPoint] = [:]
    init(rows: [String], hasShift: Bool) {
        self.rows = rows
        self.hasShift = hasShift
        for (r, row) in rows.enumerated() {
            let left = r == 2 && hasShift ? 1 : 0
            let count = row.count + left + (r == 2 ? 1 : 0)
            for (i, key) in row.enumerated() {
                let x = (Double(i + left) + 0.5) * 11 / Double(count)
                positions[key] = CGPoint(x: x, y: Double(r) + 0.5)
            }
        }
        if positions["آ"] == nil { positions["آ"] = positions["ا"] }
        positions["أ"] = positions["ا"]
        positions["ؤ"] = positions["و"]
        positions["ئ"] = positions["ی"]
    }

    func trace(_ word: String) -> [CGPoint]? {
        var path = [CGPoint]()
        for scalar in word.unicodeScalars {
            if scalar.value == 0x200c || CharacterSet.nonBaseCharacters.contains(scalar) { continue }
            guard let p = positions[Character(scalar)] else { return nil }
            if path.last != p { path.append(p) }
        }
        return path.count > 1 ? path : nil
    }
}

struct GlidePrediction {
    var choices: [String] = []
    var confident = false
}

enum Glide {
    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    // Resampling by distance, not time, ignores pauses and duplicate letters.
    private static func resample(_ points: [CGPoint]) -> (samples: [CGPoint], length: CGFloat)? {
        guard points.count > 1 else { return nil }
        var lengths: [CGFloat] = [0]
        for i in 1..<points.count { lengths.append(lengths[i - 1] + distance(points[i - 1], points[i])) }
        guard let total = lengths.last, total > 0.4 else { return nil }
        var index = 1
        var output = [CGPoint]()
        for n in 0...23 {
            let target = total * CGFloat(n) / 23
            while index < points.count - 1 && lengths[index] < target { index += 1 }
            let t = (target - lengths[index - 1]) / max(0.00001, lengths[index] - lengths[index - 1])
            let a = points[index - 1]
            let b = points[index]
            output.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return (output, total)
    }

    // Remove small wobbles before estimating length. Keep the two landing points
    // intact, as they are often more useful than the parts between corners.
    private static func smooth(_ path: [CGPoint]) -> [CGPoint] {
        guard path.count > 2 else { return path }
        var result = [path[0]]
        for i in 1..<(path.count - 1) {
            let a = path[i - 1]
            let b = path[i]
            let c = path[i + 1]
            if distance(a, b) + distance(b, c) < 1.15 {
                result.append(CGPoint(x: (a.x + 3 * b.x + c.x) / 5, y: (a.y + 3 * b.y + c.y) / 5))
            } else {
                result.append(b)
            }
        }
        result.append(path[path.count - 1])
        return result
    }

    // Banded dynamic time warping. A rounded corner may arrive earlier or
    // later, but paths must visit the turns in order and in both directions.
    private static func deviation(_ actual: [CGPoint], _ expected: [CGPoint]) -> CGFloat {
        let n = actual.count
        var prev = [CGFloat](repeating: .infinity, count: n + 1)
        var row = prev
        prev[0] = 0
        for i in 1...n {
            let from = max(1, i - 4)
            let to = min(n, i + 4)
            row[from - 1] = .infinity
            if to < n { row[to + 1] = .infinity }
            for j in from...to {
                let x = actual[i - 1].x - expected[j - 1].x
                let y = actual[i - 1].y - expected[j - 1].y
                row[j] = x * x + y * y + min(prev[j - 1], min(row[j - 1], prev[j]) + 0.045)
            }
            swap(&prev, &row)
        }
        return sqrt(prev[n] / CGFloat(n))
    }

    static func predict(
        _ path: [CGPoint], grid: GlideGrid, buckets: [Character: [String]], endings: [Character: [Character: [Int]]],
        favorites: Set<String>, context: Set<String>,
        database: PersianDatabase? = nil, manual: Set<String> = [], learned: [String] = []
    ) -> GlidePrediction {
        guard let first = path.first, let last = path.last, let actual = resample(smooth(path)),
            actual.length > 0.65
        else { return GlidePrediction() }
        struct Candidate {
            let word: String
            let score, error: CGFloat
            let requiresTap: Bool
        }
        var scores = [Candidate]()
        func consider(_ word: String, near: CGFloat, cost: CGFloat, requiresTap: Bool) {
            guard
                let final = word.unicodeScalars.last(where: {
                    $0.value != 0x200c && !CharacterSet.nonBaseCharacters.contains($0)
                }), let end = grid.positions[Character(final)]
            else { return }
            let far = distance(end, last)
            guard far < 1.08, let ideal = grid.trace(word), let sample = resample(ideal) else { return }
            let ratio = sample.length / actual.length
            guard (0.55...1.95).contains(ratio) else { return }
            let shape = deviation(actual.samples, sample.samples)
            guard shape < (requiresTap ? 0.63 : 0.85) else { return }
            let lengthPenalty = abs(log(ratio)) * (ratio > 1 ? 0.28 : 0.51)
            let fit = shape + (near + far) * 0.33 + lengthPenalty
            let score = fit + cost - (context.contains(word) ? 0.16 : 0)
            scores.append(Candidate(word: word, score: score, error: fit, requiresTap: requiresTap))
        }
        let mobile = grid.rows == PersianLayout.mobile.rows
        for (letter, start) in grid.positions {
            let near = distance(start, first)
            guard near < 1.03 else { continue }
            if let words = buckets[letter], let byEnd = endings[letter] {
                for (end, point) in grid.positions where distance(point, last) < 1.08 {
                    for rank in byEnd[end] ?? [] {
                        let word = words[rank]
                        let cost = favorites.contains(word) ? 0 : 0.06 + log(CGFloat(rank + 1)) * 0.014
                        consider(
                            word, near: near, cost: cost, requiresTap: manual.contains(word) && !context.contains(word))
                    }
                }
            }
            guard let database, near < 0.72 else { continue }
            for (end, point) in grid.positions where distance(point, last) < 0.72 {
                for entry in database.swipeWords(
                    from: letter, to: end, length: actual.length, sample: mobile ? actual.samples : nil)
                {
                    let cost: CGFloat = entry.strength >= 4 ? 0.15 : entry.strength > 0 ? 0.23 : 0.31
                    consider(entry.word, near: near, cost: cost, requiresTap: true)
                }
            }
        }
        for word in learned {
            guard let initial = word.first, let start = grid.positions[initial] else { continue }
            let near = distance(start, first)
            if near < 0.85 { consider(word, near: near, cost: 0.11, requiresTap: true) }
        }
        scores.sort { a, b in a.score == b.score ? a.word < b.word : a.score < b.score }
        // Drop duplicate spellings with different combining marks or joiners.
        var seen = Set<String>()
        var top = [Candidate]()
        for candidate in scores {
            let letters = String(
                candidate.word.unicodeScalars.filter {
                    $0.value != 0x200c && !CharacterSet.nonBaseCharacters.contains($0)
                })
            if seen.insert(letters).inserted { top.append(candidate) }
            if top.count == 3 { break }
        }
        guard let best = top.first, best.error < 1.18 else { return GlidePrediction() }
        let margin = top.count > 1 ? top[1].score - best.score : .infinity
        // Exact and nearly exact traces need a smaller lead over the runner-up.
        // Ties (e.g. repeated letters) always require explicit disambiguation.
        let minLead: CGFloat = best.error < 0.48 ? 0.055 : 0.095
        // An uncommon spelling can match the geometry better even after
        // frequency pushes it down. Let the user resolve that conflict.
        let conflict =
            !context.contains(best.word) && top.dropFirst().contains { $0.requiresTap && $0.error <= best.error + 0.02 }
        let confident = !conflict && !best.requiresTap && best.error < 0.76 && margin > minLead && actual.length > 0.78
        return GlidePrediction(choices: top.map(\.word), confident: confident)
    }
}

struct CursorMotion {
    private var moved = 0
    mutating func steps(horizontal: CGFloat, rtl: Bool) -> Int {
        let target = Int(horizontal / 11)
        let result = target - moved
        moved = target
        return rtl ? -result : result
    }
}
