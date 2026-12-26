import XCTest

@testable import VazheCore

final class KeyGestureTests: XCTestCase {
    let grid = GlideGrid(rows: PersianLayout.mobile.rows, hasShift: false)

    func testPopoversForSingleAndMultipleKeys() {
        let alif = KeyAlternates.choices(for: "ا", row: 1, index: 5, language: "fa", persianDigits: true)
        XCTAssertEqual(alif, ["آ", "أ", "إ", "ٱ"])
        XCTAssertEqual(KeyAlternates.choices(for: "و", row: 2, index: 8, language: "fa", persianDigits: false), ["ؤ"])
        XCTAssertEqual(
            KeyAlternates.choices(for: "ه", row: 0, index: 6, language: "fa", persianDigits: true), ["۷", "ۀ", "ة"])
        XCTAssertEqual(
            KeyAlternates.choices(for: "e", row: 0, index: 2, language: "en", persianDigits: true).first, "3")
        XCTAssertTrue(KeyAlternates.choices(for: "p", row: 1, index: 5, language: "en", persianDigits: true).isEmpty)
    }

    func testStripFitsEdgesAndDragReachesEachAlternative() throws {
        for width: CGFloat in [240, 320, 393, 820] {
            for x: CGFloat in [14, width / 2, width - 14] {
                for labels in [["آ"], ["آ", "أ", "إ", "ٱ"], ["á", "à", "â", "ä", "ã", "å", "æ"]] {
                    let center = CGPoint(x: x, y: 64)
                    let picker = AlternateStrip(values: labels, keyCenter: center, width: width)
                    XCTAssertGreaterThanOrEqual(picker.left, 0)
                    XCTAssertLessThanOrEqual(picker.left + picker.width, width + 0.001)
                    let initial = try XCTUnwrap(picker.selection(at: center, height: 42))
                    XCTAssertEqual(picker.labels[initial], labels.first)
                    for i in labels.indices {
                        let point = CGPoint(x: picker.left + (CGFloat(i) + 0.5) * picker.slot, y: 19)
                        XCTAssertEqual(picker.selection(at: point, height: 42), i)
                    }
                    XCTAssertNil(picker.selection(at: CGPoint(x: x, y: 147), height: 42))
                }
            }
        }
    }

    func testQuickSpaceSlideAndCursorAreExclusive() {
        var tap = SpaceInteraction()
        tap.move(x: 5, y: -2)
        XCTAssertEqual(tap.mode, .tap)
        tap.hold()
        tap.move(x: -82, y: 3)
        XCTAssertEqual(tap.mode, .cursor)
        XCTAssertEqual(tap.offset, 0)
        var slide = SpaceInteraction()
        slide.move(x: -19, y: 2)
        slide.hold()
        slide.move(x: -40, y: 3)
        XCTAssertEqual(slide.mode, .slide)
        XCTAssertEqual(slide.offset, 1)
        slide.move(x: 40, y: 0)
        XCTAssertEqual(slide.offset, -1)
        slide.move(x: 48, y: 67)
        XCTAssertEqual(slide.offset, 0)
        slide.move(x: 3, y: 0)
        XCTAssertEqual(slide.offset, 0)
    }

    func testLanguageCycleUsesEnabledOrder() {
        let list = Array(Language.presets.prefix(3))
        XCTAssertEqual(SpaceInteraction.language(in: list, current: .persian, offset: -1), list.last)
        XCTAssertEqual(SpaceInteraction.language(in: list, current: .persian, offset: 1), .english)
        XCTAssertEqual(SpaceInteraction.language(in: list, current: list[2], offset: 1), .persian)
        XCTAssertEqual(SpaceInteraction.language(in: [.english], current: .english, offset: -1), .english)
        XCTAssertNil(SpaceInteraction.language(in: [], current: .persian, offset: 1))
    }

    func testAmbiguousSwipeRequiresChoiceAndContextCanResolveTie() throws {
        let lex = Lexicon(language: .persian, personal: "سلم سلام")
        let path = try XCTUnwrap(grid.trace("سلام"))
        let options = lex.prediction(path, grid: grid, previous: "")
        XCTAssertFalse(options.confident)
        XCTAssertTrue(options.choices.contains("سلام"))
        XCTAssertTrue(options.choices.contains("سلم"))
        let morning = try XCTUnwrap(grid.trace("بخیر"))
        let both = Lexicon(language: .persian, personal: "بخیر بخییر")
        XCTAssertFalse(both.prediction(morning, grid: grid, previous: "").confident)
        let context = both.prediction(morning, grid: grid, previous: "صبح")
        XCTAssertTrue(context.confident)
        XCTAssertEqual(context.choices.first, "بخیر")
    }

    func testNoMatchingWordForWanderingAndVeryShortPaths() {
        let lex = Lexicon(language: .persian)
        let a = CGPoint(x: 2.5, y: 1.5)
        let b = CGPoint(x: 7.5, y: 1.5)
        let short = lex.prediction([a, CGPoint(x: 2.7, y: 1.4)], grid: grid, previous: "")
        XCTAssertTrue(short.choices.isEmpty)
        let wander = lex.prediction(Array(repeating: [a, b], count: 12).flatMap { $0 }, grid: grid, previous: "")
        XCTAssertFalse(wander.confident)
    }

    func testNoisyRoundedPersianSwipes() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/fa.txt")
        let lex = Lexicon(language: .persian, dictionary: try String(contentsOf: file, encoding: .utf8))
        for word in [
            "سلام", "می‌دونم", "می‌خوام", "خانه", "ممنون", "خداحافظ", "برنامه", "چطوری", "برگشتم", "تهران", "می‌شه",
        ] {
            let ideal = try XCTUnwrap(grid.trace(word))
            var points = [ideal[0]]
            for (p, q) in zip(ideal, ideal.dropFirst()) {
                for j in 1...8 {
                    let t = CGFloat(j) / 8
                    let x = p.x + (q.x - p.x) * t + 0.24 * sin(CGFloat(points.count) * 0.46)
                    let y = p.y + (q.y - p.y) * t + 0.20 * cos(CGFloat(points.count) * 0.57)
                    points.append(CGPoint(x: x, y: y))
                }
            }
            let raw = points
            for i in 1..<(raw.count - 1) {
                points[i].x = (raw[i - 1].x + raw[i].x + raw[i + 1].x) / 3
                points[i].y = (raw[i - 1].y + raw[i].y + raw[i + 1].y) / 3
            }
            let result = lex.prediction(points, grid: grid, previous: "")
            XCTAssertTrue(result.choices.contains(word), "\(word): \(result)")
            if result.confident { XCTAssertEqual(result.choices.first, word) }
        }
    }
}
