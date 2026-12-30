import Foundation

/// Deterministic generated Persian inputs. Compare cold/filled personal indexes
/// on the same host. Excludes view rendering, storage and initial corpus load.
@main
struct VocabularyBenchmark {
    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: "Resources/fa-vazhe.vkd"), options: .mappedIfSafe)
        let context = PersianContext(
            try String(contentsOfFile: "Resources/fa-context.tsv", encoding: .utf8),
            database: PersianDatabase(data))
        let dictionary = try String(contentsOfFile: "Resources/fa.txt", encoding: .utf8)
        let lex = Lexicon(language: .persian, dictionary: dictionary, context: context)
        let grid = GlideGrid(rows: PersianLayout.mobile.rows, hasShift: false)
        let words = ["نمی‌تونستم", "واژه", "سلام", "دوستان", "میکروفون", "برنامه", "خانه", "دیتابیس", "فردا", "نمی‌دونم"]
        let paths = words.compactMap { grid.trace($0) }
        var memory = PersonalVocabulary()
        let letters = Array(grid.rows.joined())
        for a in letters {
            for b in letters {
                let key = String(a) + "واژه" + String(b)
                for _ in 1...2 {
                    memory.record([key])
                    for tail in ["سلام", "جلسه", "کتاب", "بیا"] { memory.record([key, tail]) }
                }
            }
        }
        let book = PhraseBook()
        var checksum = 0
        func measure(_ history: PersonalVocabulary) {
            var typing = [Double]()
            var swipe = [Double]()
            for i in 0..<210 {
                let word = words[i % words.count]
                let prefix = String(word.prefix(4))
                let path = paths[i % paths.count]
                let t = DispatchTime.now().uptimeNanoseconds
                checksum += history.matches(prefix).count + lex.suggestions(prefix).count
                checksum += book.options(after: word, memory: history, fallback: lex.nextWords(after: word + " ")).count
                let u = DispatchTime.now().uptimeNanoseconds
                let learned = history.glideWords(from: path[0], grid: grid)
                checksum += lex.prediction(path, grid: grid, previous: "", learned: learned).choices.count
                let v = DispatchTime.now().uptimeNanoseconds
                if i >= 10 {
                    typing.append(Double(u - t) / 1e6)
                    swipe.append(Double(v - u) / 1e6)
                }
            }
            print(
                "words=\(history.wordCount) phrases=\(history.phraseCount) typing-ms-p50/p95=\(typing.sorted()[99])/\(typing.sorted()[189]) swipe-ms-p50/p95=\(swipe.sorted()[99])/\(swipe.sorted()[189])"
            )
        }
        measure(PersonalVocabulary())
        measure(memory)
        print("checksum=\(checksum)")
    }
}
