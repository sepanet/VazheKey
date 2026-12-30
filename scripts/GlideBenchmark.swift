// Run from the repository root as described in docs/testing.fa.md.
// Synthetic regression data only. This never records or reads user input.
import Foundation

@main
struct GlideBenchmark {
    private var seed: UInt64 = 714319

    private mutating func jitter(_ magnitude: CGFloat) -> CGFloat {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        return (CGFloat(seed >> 40) / 8_388_608 - 1) * magnitude
    }

    private mutating func gesture(_ points: [CGPoint]) -> [CGPoint] {
        let corners = points.map { point in
            CGPoint(x: point.x + jitter(0.37), y: point.y + jitter(0.37))
        }
        var path = [corners[0]]
        for (start, end) in zip(corners, corners.dropFirst()) {
            let count = 3 + Int(Glide.distance(start, end) * 2)
            for i in 1...count {
                let t = CGFloat(i) / CGFloat(count)
                let x = start.x + (end.x - start.x) * t + jitter(0.07)
                let y = start.y + (end.y - start.y) * t + jitter(0.07)
                path.append(CGPoint(x: x, y: y))
            }
        }
        for _ in 0..<3 {
            let raw = path
            for i in 1..<(path.count - 1) {
                path[i].x = (raw[i - 1].x + raw[i].x * 2 + raw[i + 1].x) / 4
                path[i].y = (raw[i - 1].y + raw[i].y * 2 + raw[i + 1].y) / 4
            }
        }
        return path
    }

    static func main() throws {
        let dictionary = try String(contentsOfFile: "Resources/fa.txt", encoding: .utf8)
        let data = try Data(contentsOf: URL(fileURLWithPath: "Resources/fa-vazhe.vkd"), options: .mappedIfSafe)
        let context = PersianContext(database: PersianDatabase(data))
        let lexicon = Lexicon(language: .persian, dictionary: dictionary, context: context)
        let grid = GlideGrid(rows: PersianLayout.mobile.rows, hasShift: false)
        let words = dictionary.split(whereSeparator: \.isWhitespace).map(String.init)
            .filter { (3...10).contains($0.count) && grid.trace($0) != nil }
            .enumerated()
            // Keep the stride used for tuning (multiples of 71) out of this sample.
            .filter { $0.offset % 71 != 0 && $0.offset % 37 == 15 }
            .map(\.element).prefix(500)
        var benchmark = GlideBenchmark()
        var first = 0
        var topThree = 0
        var wrong = 0
        var inserted = 0
        var empty = 0
        for word in words {
            guard let points = grid.trace(word) else { continue }
            let path = benchmark.gesture(points)
            #if BASELINE
                let choices = lexicon.glide(path, grid: grid)
                let automatic = !choices.isEmpty
            #else
                let result = lexicon.prediction(path, grid: grid, previous: "")
                let choices = result.choices
                let automatic = result.confident
            #endif
            if choices.isEmpty { empty += 1 }
            if choices.first == word { first += 1 }
            if choices.contains(word) { topThree += 1 }
            if automatic {
                inserted += 1
                if choices.first != word { wrong += 1 }
            }
        }
        print("paths \(words.count), first \(first), top three \(topThree)")
        print(
            "inserted \(inserted), incorrect insertions \(wrong), awaiting choice \(words.count-inserted-empty), empty \(empty)"
        )
    }
}
