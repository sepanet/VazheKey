import Foundation

enum PersianLayout: String, Codable, CaseIterable {
    case mobile, compact, standard, classic
    var name: String {
        switch self {
        case .mobile: return "مانند Gboard"
        case .compact: return "جمع‌وجور • HeliBoard"
        case .standard: return "استاندارد فارسی"
        case .classic: return "کلاسیک VazheKey"
        }
    }
    var rows: [String] {
        switch self {
        case .mobile: return ["ضصقفغعهخحجچ", "شسیبلاتنمکگ", "ظطژزرذدپوث"]
        case .compact: return ["ضصثقفغعهخحج", "شسیبلاتنمکگ", "ظطژزرذدپوچ"]
        case .standard: return ["ضصثقفغعهخحجچ", "شسیبلاتنمکگ", "ظطزرذدپوژ"]
        case .classic: return Language.persian.rows
        }
    }
    var fullRows: Bool { self == .mobile || self == .compact }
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

    static func match(_ path: [CGPoint], grid: GlideGrid, candidates: [String]) -> [String] {
        guard let actual = resample(path), let first = path.first, let last = path.last else { return [] }
        var scores: [(String, CGFloat)] = []
        for (rank, word) in candidates.enumerated() {
            guard let ideal = grid.trace(word), let start = ideal.first, let end = ideal.last else { continue }
            let near = distance(start, first)
            let far = distance(end, last)
            guard near < 1.05, far < 1.16, let sample = resample(ideal) else { continue }
            let ratio = sample.length / actual.length
            guard (0.36...2.15).contains(ratio) else { continue }
            var sum: CGFloat = 0
            // A small local alignment window tolerates rounded corners.
            for (i, p) in actual.samples.enumerated() {
                var best = distance(p, sample.samples[i])
                for j in max(0, i - 2)...min(23, i + 2) where i != j {
                    best = min(best, distance(p, sample.samples[j]) + CGFloat(abs(i - j)) * 0.15)
                }
                sum += best * best
            }
            let deviation = sqrt(sum / CGFloat(actual.samples.count))
            guard deviation < 1.05 else { continue }
            let score = deviation + (near + far) * 0.43 + abs(log(ratio)) * 0.38 + log(CGFloat(rank + 1)) * 0.024
            scores.append((word, score))
        }
        return scores.sorted { $0.1 < $1.1 }.prefix(3).map { $0.0 }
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
