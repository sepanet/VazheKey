import XCTest

@testable import VazheCore

final class PersianRepairTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources")

    private static let stats = PersianContext(
        (try? String(
            contentsOf: resources.appendingPathComponent("fa-context.tsv"), encoding: .utf8)) ?? "")
    private static let lex = Lexicon(
        language: .persian,
        dictionary: (try? String(
            contentsOf: resources.appendingPathComponent("fa.txt"), encoding: .utf8)) ?? "", context: stats)

    func testStatisticalTableAndRareForms() {
        let data = Self.stats
        XCTAssertGreaterThan(data.count("بیشتر"), data.count("بستر"))
        XCTAssertGreaterThan(data.pair("خیلی", "خوب"), 1)
        XCTAssertEqual(data.pair("خیلی", "گل‌آلود"), 0)
        XCTAssertTrue(data.completions("دانش").contains("دانشگاه"))
        let sample = PersianContext("شهر\t12\tمن\t4\nشهریار\t1\nبد\t-1\nآب\t4\tمن\n")
        XCTAssertEqual(sample.pair("شهر", "من"), 4)
        XCTAssertEqual(sample.count("شهریار"), 1)
        XCTAssertFalse(sample.completions("شه").contains("شهریار"))
        XCTAssertEqual(sample.count("آب"), 0)
        XCTAssertEqual(sample.count("بد"), 0)
    }

    func testSpaceAndSuggestionAgreeOnGluedWords() throws {
        for (joined, expected) in [
            ("سلامخوبی", "سلام خوبی"), ("سلامدنیا", "سلام دنیا"), ("دوکلمه", "دو کلمه"),
            ("صبحبخیر", "صبح بخیر"), ("خیلیخوب", "خیلی خوب"), ("هوشمصنوعی", "هوش مصنوعی"),
            ("اینبرنامه", "این برنامه"), ("اینیک", "این یک"), ("دوستتدارم", "دوستت دارم"),
            ("کیبوردفارسی", "کیبورد فارسی"), ("امروزهوا", "امروز هوا"),
            ("خواهشمیکنم", "خواهش می‌کنم"), ("منمیخوام", "من می‌خوام"), ("خیلیوقتها", "خیلی وقت‌ها"),
            ("برنامهجدید", "برنامه جدید"), ("انتخابمتن", "انتخاب متن"), ("انهاباید", "آنها باید"),
        ] {
            let lex = Self.lex
            let edit = try XCTUnwrap(lex.spaceEdit(before: "قبلاً " + joined, after: "!", enabled: true), joined)
            XCTAssertEqual(edit.original, joined)
            XCTAssertEqual(edit.replacement, expected + " ", joined)
            XCTAssertEqual(lex.suggestions(joined, previous: "قبلاً").first, expected)
            XCTAssertNil(lex.spaceEdit(before: joined, after: nil, enabled: false))
        }
    }

    func testJoinersAndTypos() {
        for (typed, expected) in [
            ("بیستر", "بیشتر"), ("وفتها", "وقت‌ها"), ("وقتها", "وقت‌ها"),
            ("نرمافزار", "نرم‌افزار"), ("کتابها", "کتاب‌ها"), ("میکنم", "می‌کنم"),
            ("ميكنم", "می‌کنم"), ("کتابخاهن", "کتابخانه"),
        ] {
            XCTAssertEqual(
                Self.lex.spaceEdit(before: typed, after: nil, enabled: true)?.replacement, expected + " ", typed)
        }
    }

    func testRealWordsInflectionsAndNegativeFormsStayIntact() {
        for word in [
            "کتابخانه", "دانشگاه", "خانه", "هوشمند", "میوه", "ماست", "باتری", "بهتری", "سلام", "نرم‌افزار",
            "کتاب‌ها", "می‌روم", "می‌نشستم", "نمی‌اندیشد", "دستگاهم", "لبخندش", "مخالفینت", "گناهش", "ندادید",
        ] {
            XCTAssertNil(Self.lex.spaceEdit(before: word, after: nil, enabled: true), word)
        }
    }

    func testPreviousWordCanResolveAnAmbiguousTypo() {
        // The same input has two plausible repairs. Context breaks the tie.
        let stats = PersianContext("بیشتر\t25\nبستر\t65\nهزینه\t33\tبیشتر\t20\nنوع\t22\tبستر\t10\n")
        let lex = Lexicon(language: .persian, context: stats)
        XCTAssertNil(lex.spaceEdit(before: "بیستر", after: nil, enabled: true))
        XCTAssertEqual(lex.suggestions("بیستر", previous: "هزینه").first, "بیشتر")
        XCTAssertEqual(lex.suggestions("بیستر", previous: "نوع").first, "بستر")
        XCTAssertEqual(lex.spaceEdit(before: "هزینه بیستر", after: nil, enabled: true)?.replacement, "بیشتر ")
        XCTAssertEqual(lex.spaceEdit(before: "نوع بیستر", after: nil, enabled: true)?.replacement, "بستر ")
        XCTAssertNil(lex.spaceEdit(before: "هزینه، بیستر", after: nil, enabled: true))
        XCTAssertNil(lex.spaceEdit(before: "هزینه\nبیستر", after: nil, enabled: true))
    }

    func testMultiplePlausibleBoundariesAreOnlySuggested() {
        let synthetic = PersianContext("نور\t10\nآباد\t10\nنورا\t10\nباد\t10\n")
        let lex = Lexicon(language: .persian, context: synthetic)
        let token = "نوراباد"
        let custom = Lexicon(language: .persian, context: PersianContext("نور\t10\nاباد\t10\nنورا\t10\nباد\t10\n"))
        XCTAssertEqual(Set(custom.suggestions(token)), Set(["نور اباد", "نورا باد"]))
        XCTAssertNil(custom.spaceEdit(before: token, after: nil, enabled: true))
        XCTAssertTrue(lex.suggestions("نورآباد").contains("نور آباد"))
    }

    func testNeverTouchPersonalWordsOrSensitiveBoundaries() {
        let custom = Lexicon(language: .persian, personal: "سلامخوبی وقتها تس بیستر", context: Self.stats)
        for word in ["سلامخوبی", "وقتها", "تس", "بیستر"] {
            XCTAssertNil(custom.spaceEdit(before: word, after: nil, enabled: true), word)
        }
        for word in ["https://سلامخوبی", "@سلامخوبی", "#سلامخوبی", "تست_سلامخوبی", "۱۲سلامخوبی"] {
            XCTAssertNil(Self.lex.spaceEdit(before: word, after: "", enabled: true))
        }
        XCTAssertNil(Self.lex.spaceEdit(before: "سلامخوبی", after: "م", enabled: true))
        XCTAssertTrue(Self.lex.suggestions("سلامخوبی").count <= 3)
        XCTAssertNil(Lexicon(language: .english).spaceEdit(before: "سلامخوبی", after: nil, enabled: true))
    }

    func testFallbackBeforeTableLoadsAndNextWord() {
        let lex = Lexicon(language: .persian)
        XCTAssertEqual(lex.spaceEdit(before: "دوکلمه", after: nil, enabled: true)?.replacement, "دو کلمه ")
        XCTAssertTrue(Self.lex.nextWords(after: "یکی ").contains("از"))
        XCTAssertTrue(Self.lex.suggestions("بی", previous: "خیلی").contains("بیشتر"))
    }

    func testPersianShortWordsSoundsAndTitles() {
        for (input, expected) in [
            ("ایا", "آیا"), ("ملا", "مثلا"), ("غط", "غلط"), ("همچنن", "همچنین"), ("ازافه", "اضافه"),
        ] {
            for lex in [Self.lex, Lexicon(language: .persian)] {
                XCTAssertEqual(
                    lex.spaceEdit(before: input, after: nil, enabled: true)?.replacement, expected + " ", input)
                XCTAssertEqual(lex.suggestions(input).first, expected)
                XCTAssertNil(lex.spaceEdit(before: input, after: nil, enabled: false))
                XCTAssertNil(lex.spaceEdit(before: "@" + input, after: nil, enabled: true))
            }
        }
        let custom = Lexicon(language: .persian, personal: "ملا غط")
        XCTAssertNil(custom.spaceEdit(before: "ملا", after: nil, enabled: true))
        XCTAssertNil(custom.spaceEdit(before: "غط", after: nil, enabled: true))
        XCTAssertNil(Self.lex.spaceEdit(before: "جناب ملا", after: nil, enabled: true))
        XCTAssertNil(Self.lex.spaceEdit(before: "ملا", after: " صدرا", enabled: true))
        let synthetic = Lexicon(language: .persian, context: PersianContext("آرزو\t95\nصورت\t95\nساعت\t95\n"))
        for (input, expected) in [("ارزو", "آرزو"), ("ثورت", "صورت"), ("سعت", "ساعت")] {
            XCTAssertEqual(
                synthetic.spaceEdit(before: input, after: nil, enabled: true)?.replacement, expected + " ", input)
        }
    }
}
