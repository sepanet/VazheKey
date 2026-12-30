import XCTest

@testable import VazheCore

final class PersonalVocabularyTests: XCTestCase {
    func testOnlyRepeatedPhrasesPersistAndManualTakesPriority() throws {
        var memory = PersonalVocabulary()
        let sentence = ["فردا", "جلسه", "داریم"]
        for i in 1...sentence.count { memory.record(Array(sentence.prefix(i))) }
        XCTAssertFalse(memory.contains("جلسه"))
        XCTAssertTrue(memory.phrases(after: "فردا").isEmpty)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(memory), as: UTF8.self).contains("جلسه"))
        for i in 1...sentence.count { memory.record(Array(sentence.prefix(i))) }
        let stored = try JSONDecoder().decode(PersonalVocabulary.self, from: JSONEncoder().encode(memory))
        XCTAssertTrue(stored.contains("جلسه"))
        XCTAssertTrue(stored.matches("جل").contains("جلسه"))
        XCTAssertEqual(stored.phrases(after: "فردا").first, "جلسه داریم")
        let manual = PhraseBook("فردا تعطیل است\nسلام خوبی")
        XCTAssertEqual(
            manual.options(after: "فردا", memory: stored, fallback: ["جلسه", "امتحان"]),
            ["تعطیل است", "جلسه داریم", "امتحان"])
        XCTAssertTrue(PhraseBook().options(after: "فردا", memory: PersonalVocabulary(), fallback: []).isEmpty)
        XCTAssertFalse(memory.record(["نشانی", "test@example.org"]))
        XCTAssertFalse(memory.record(["شماره", "۱۲۳۴"]))
    }

    func testCaptureRequiresOwnInputAndResetsBetweenFields() {
        var capture = TypingRun()
        var id = UUID()
        var before = "عبارت قبلی "
        func enter(_ value: String, allowed: Bool = true) -> [String] {
            var result = [String]()
            for letter in value {
                result = capture.key(String(letter), before: before, document: id, allowed: allowed)
                before.append(letter)
            }
            return result
        }
        XCTAssertEqual(enter("سلام "), ["سلام"])
        XCTAssertEqual(enter("خوبی؟"), ["سلام", "خوبی"])
        XCTAssertEqual(enter(" سلام "), ["سلام"])
        before = "متن جایگزین "
        XCTAssertEqual(enter("جدید "), ["جدید"])
        id = UUID()
        XCTAssertEqual(enter("گوشی "), ["گوشی"])
        XCTAssertEqual(enter("شماره۱۲۳ "), [])
        XCTAssertEqual(enter("رمز ", allowed: false), [])
        XCTAssertEqual(enter("پیام "), ["پیام"])
        XCTAssertEqual(capture.key("جمله کپی شده", before: before, document: id, allowed: true), [])
        XCTAssertEqual(enter("سلام "), ["سلام"])
        XCTAssertEqual(enter("می‌تونم "), ["سلام", "می‌تونم"])
    }

    func testGlideRequiresTapForLearnedAndManuallyAddedNames() throws {
        var memory = PersonalVocabulary()
        let name = "سپنتیار"
        for _ in 1...2 { memory.record([name]) }
        let grid = GlideGrid(rows: PersianLayout.mobile.rows, hasShift: false)
        let path = try XCTUnwrap(grid.trace(name))
        let words = memory.glideWords(from: path[0], grid: grid)
        XCTAssertTrue(words.contains(name))
        let result = Lexicon(language: .persian).prediction(path, grid: grid, previous: "", learned: words)
        XCTAssertTrue(result.choices.contains(name))
        XCTAssertFalse(result.confident)
        let manual = Lexicon(language: .persian, personal: name).prediction(path, grid: grid, previous: "")
        XCTAssertTrue(manual.choices.contains(name))
        XCTAssertFalse(manual.confident)
    }

    func testBoundedStorageAndBackwardCompatibility() throws {
        var memory = PersonalVocabulary()
        let letters = Array("ابپتثجچحخدذرزژسشصضطظعغفقکگلمنوهی")
        for a in letters {
            for b in letters {
                let key = "واژه" + String(a) + String(b)
                for _ in 1...2 {
                    memory.record([key])
                    memory.record([key, "جدید"])
                }
            }
        }
        XCTAssertLessThanOrEqual(memory.wordCount, 64)
        XCTAssertLessThanOrEqual(memory.phraseCount, 256)
        let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(Preferences()))
        XCTAssertNil(restored.learningID)
        XCTAssertNil(restored.personalPhrases)
    }
}
