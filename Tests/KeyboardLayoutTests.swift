import XCTest

@testable import VazheCore

final class KeyboardLayoutTests: XCTestCase {
    func testToolbarAndWideReturnKey() {
        for width in [CGFloat(312), 367, 382, 422, 800] {
            XCTAssertGreaterThanOrEqual(KeyWidths.tools(width), 102)
            XCTAssertGreaterThanOrEqual(width - KeyWidths.tools(width), width * 0.67)
            for simple in [true, false] {
                for rtl in [true, false] {
                    for globe in [true, false] {
                        let widths = KeyWidths.bottom(width: width, simple: simple, rtl: rtl, globe: globe)
                        let count = CGFloat(4 + (globe ? 1 : 0) + (rtl ? 1 : 0) + (simple ? 0 : 2))
                        let regular = (width - widths.space - widths.enter - 4 * count) / (count - 1)
                        XCTAssertEqual(widths.enter, regular * 1.2, accuracy: 0.001)
                        XCTAssertTrue(widths.space > 60)
                    }
                }
            }
        }
    }

    func testCommonGridFitsAllHeightsAndKeepsGlideCentres() {
        for height: CGFloat in [170, 192, 216, 226, 240, 256, 272, 320] {
            let metrics = KeyboardMetrics(height: height)
            let space = 2 * KeyboardMetrics.inset + metrics.bar + KeyboardMetrics.belowBar
            XCTAssertEqual(space + metrics.characterHeight + metrics.gap + metrics.keyHeight, height, accuracy: 0.01)
            XCTAssertLessThanOrEqual(metrics.previewHeight + 8, metrics.bar + KeyboardMetrics.belowBar)
            for row in 0..<3 {
                let point = CGPoint(x: 215, y: metrics.centerY(row: row))
                let match = metrics.gridPoint(point, width: 430)
                XCTAssertEqual(match.x, 5.5, accuracy: 0.001)
                XCTAssertEqual(match.y, CGFloat(row) + 0.5, accuracy: 0.001)
            }
        }
        let reference = KeyboardMetrics(height: CGFloat(Appearance().points(landscape: false)))
        XCTAssertEqual(reference.keyHeight, 45.5)
        XCTAssertEqual(reference.gap, 11)
        XCTAssertEqual(Appearance(height: 236, theme: .dark).points(landscape: false), 236)
    }

    func testBothCommonLayoutsPlaceChehBesideJim() throws {
        for layout in [PersianLayout.mobile, .compact] {
            let first = Array(layout.rows[0])
            let jim = try XCTUnwrap(first.firstIndex(of: "ج"))
            XCTAssertEqual(first[jim + 1], "چ")
            XCTAssertEqual(layout.rows[2].last, "ث")
            XCTAssertEqual(Set(layout.rows.joined()).count, 32)
        }
        let previous = try JSONDecoder().decode(PersianLayout.self, from: Data(#""compact""#.utf8))
        XCTAssertEqual(previous.rows[2].last, "ث")
        XCTAssertEqual(PersianLayout.heli.rows[2].last, "چ")
    }

    func testSpaceCommitsOnlyAnEnabledRepair() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/fa.txt")
        let lex = Lexicon(language: .persian, dictionary: try String(contentsOf: path, encoding: .utf8))
        for (misspelled, target) in [
            ("تس", "تست"), ("کتابخاهن", "کتابخانه"), ("کتاببخانه", "کتابخانه"),
            ("سلاام", "سلام"), ("میکنم", "می‌کنم"), ("میخوام", "می‌خوام"),
        ] {
            let input = "این یک " + misspelled
            let edit = try XCTUnwrap(lex.spaceEdit(before: input, after: nil, enabled: true))
            XCTAssertEqual(edit.original, misspelled)
            XCTAssertEqual(edit.replacement, target + " ")
            XCTAssertEqual(lex.suggestions(misspelled).first, target)
            XCTAssertNil(lex.spaceEdit(before: input, after: nil, enabled: false))
        }
        XCTAssertEqual(lex.spaceEdit(before: "سلام، تس", after: "!", enabled: true)?.replacement, "تست ")
        XCTAssertNil(lex.spaceEdit(before: "سلام تس", after: "ت", enabled: true))
        XCTAssertNil(lex.spaceEdit(before: "این یک تست", after: nil, enabled: true))
        XCTAssertNil(lex.spaceEdit(before: "سلا", after: nil, enabled: true))
    }

    func testOneEditRepairOnlyWhenUnambiguous() {
        let lex = Lexicon(language: .persian, dictionary: "کتابخانه")
        for typo in ["کتابخاننه", "کتاخانه", "کتابحانه", "کتابخاهن", "کتاببخانه"] {
            XCTAssertEqual(lex.spaceEdit(before: typo, after: "", enabled: true)?.replacement, "کتابخانه ", typo)
        }
        let ambiguous = Lexicon(language: .english, dictionary: "aabbb aaabb")
        XCTAssertNil(ambiguous.spaceEdit(before: "aaabbb", after: nil, enabled: true))
        let custom = Lexicon(language: .persian, personal: "تس کتابخاهن", dictionary: "کتابخانه")
        XCTAssertNil(custom.spaceEdit(before: "تس", after: nil, enabled: true))
        XCTAssertNil(custom.spaceEdit(before: "کتابخاهن", after: nil, enabled: true))
    }

    func testPreserveURLsHandlesAndIdentifiers() {
        let lex = Lexicon(language: .english)
        XCTAssertEqual(lex.spaceEdit(before: "Teh", after: nil, enabled: true)?.replacement, "The ")
        for text in ["name@teh", "https://teh", "@teh", "#teh", "var_teh", "abc.teh", "123teh"] {
            XCTAssertNil(lex.spaceEdit(before: text, after: nil, enabled: true))
        }
    }

    func testOfflineContinuations() {
        let lex = Lexicon(language: .persian)
        XCTAssertTrue(lex.nextWords(after: "یک ").contains("تست"))
        XCTAssertTrue(lex.nextWords(after: "صبح ").contains("بخیر"))
        XCTAssertTrue(lex.nextWords(after: "صبح").isEmpty)
        XCTAssertTrue(lex.nextWords(after: "good ").isEmpty)
    }

    func testClipboardPreviewDoesNotSaveAndPinDoesNotDuplicate() throws {
        let initial = Shelf.adding("قدیمی", to: [])
        XCTAssertNil(Shelf.preview(nil))
        XCTAssertNil(Shelf.preview("   \n"))
        XCTAssertNil(Shelf.preview(String(repeating: "م", count: 8001)))
        XCTAssertEqual(Shelf.preview("متن کپی"), "متن کپی")
        XCTAssertEqual(initial.map(\.text), ["قدیمی"])
        let pinned = try XCTUnwrap(Shelf.pinning("متن کپی", to: initial))
        XCTAssertEqual(pinned.first?.text, "متن کپی")
        XCTAssertEqual(pinned.first?.pinned, true)
        let again = try XCTUnwrap(Shelf.pinning("متن کپی", to: pinned))
        XCTAssertEqual(again.count, 2)
        XCTAssertEqual(again.first?.id, pinned.first?.id)
        let full = (0..<30).map { Clip(id: UUID(), text: String($0), date: Date(), pinned: true) }
        XCTAssertNil(Shelf.pinning("متن کپی", to: full))
        XCTAssertEqual(Shelf.preview("متن کپی"), "متن کپی")
    }
}
