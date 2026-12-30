// Read the samples produced by build_fa_context.py --evaluate on standard input.
// No typed text, application state or network connection is used.
import Foundation

@main
struct RepairBenchmark {
    struct Result {
        var samples = 0
        var correct = 0
        var incorrect = 0
        var offered = 0
        var joinerOnly = 0
    }

    static func main() throws {
        let dictionary = try String(contentsOfFile: "Resources/fa.txt", encoding: .utf8)
        let context = PersianContext(
            try String(contentsOfFile: "Resources/fa-context.tsv", encoding: .utf8),
            database: PersianDatabase(
                try Data(contentsOf: URL(fileURLWithPath: "Resources/fa-vazhe.vkd"), options: .mappedIfSafe)))
        let lex = Lexicon(language: .persian, dictionary: dictionary, context: context)
        var results = [String: Result]()
        while let line = readLine() {
            let fields = line.components(separatedBy: "\t")
            precondition(fields.count == 4)
            let group = fields[0]
            let previous = fields[1]
            let token = fields[2]
            let expected = fields[3]
            var result = results[group] ?? Result()
            result.samples += 1
            if let edit = lex.spaceEdit(before: previous + " " + token, after: nil, enabled: true) {
                if edit.replacement == expected + " " {
                    result.correct += 1
                } else {
                    result.incorrect += 1
                    if edit.replacement.replacingOccurrences(of: "\u{200c}", with: "") == expected.replacingOccurrences(
                        of: "\u{200c}", with: "") + " "
                    {
                        result.joinerOnly += 1
                    }
                }
            }
            if group != "valid", lex.suggestions(token, previous: previous).contains(expected) { result.offered += 1 }
            results[group] = result
        }
        precondition(results.count == 3)
        for group in results.keys.sorted() {
            guard let r = results[group] else { continue }
            let unchanged = r.samples - r.correct - r.incorrect
            print(
                "\(group) samples=\(r.samples) correct-edits=\(r.correct) wrong-edits=\(r.incorrect) untouched=\(unchanged) in-suggestions=\(r.offered) joiner-only-among-mismatches=\(r.joinerOnly)"
            )
        }
    }
}
