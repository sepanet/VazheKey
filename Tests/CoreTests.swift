import XCTest

@testable import VazheCore

final class CoreTests: XCTestCase {
    func testPersianAlphabet() {
        let keys = Language.persian.rows.joined()
        for letter in "ابپتثجچحخدذرزژسشصضطظعغفقکگلمنوهیآ" { XCTAssertTrue(keys.contains(letter), "\(letter)") }
        XCTAssertFalse(keys.contains("ي"))
        XCTAssertFalse(keys.contains("ك"))
    }

    func testBoundaries() {
        XCTAssertEqual(Writing.token("سلام، می‌خو"), "می‌خو")
        XCTAssertEqual(Writing.token("وقت👨‍👧‍👦test"), "test")
        XCTAssertEqual(Writing.token("finished "), "")
        XCTAssertEqual(Writing.token("a\nپ"), "پ")
        XCTAssertEqual(Writing.token(String(repeating: "a", count: 40)), "")
    }

    func testFirstStrong() {
        XCTAssertTrue(Writing.rtl("123 📎 سلام world", fallback: false))
        XCTAssertFalse(Writing.rtl(".. Hi سلام", fallback: true))
        XCTAssertTrue(Writing.rtl("۱۲۳", fallback: true))
        XCTAssertTrue(Writing.rtl("שלום", fallback: false))
    }

    func testOptInMarks() {
        for context in [nil, "قبلی", " "] as [String?] {
            XCTAssertEqual(Writing.insertion("س", before: context, rtl: true, enabled: true), "س")
        }
        XCTAssertEqual(Writing.insertion("س", before: "a\n", rtl: true, enabled: true), "\u{200f}س")
        XCTAssertEqual(Writing.insertion("س", before: "", rtl: true, enabled: false), "س")
        XCTAssertEqual(Writing.insertion("a", before: "", rtl: true, enabled: true), "a")
    }

    func testNormalize() {
        XCTAssertEqual(Writing.normalize("مي روم ، كتاب\nنمی دانم ؟", persian: true), "می‌روم، کتاب\nنمی‌دانم؟")
        XCTAssertEqual(Writing.normalize("عربي !", persian: false), "عربي!")
    }

    func testWords() {
        let lex = Lexicon(language: .persian, personal: "سلامتی میروم")
        XCTAssertEqual(lex.suggestions("سلا").first, "سلامتی")
        XCTAssertNil(lex.correction("میروم"))
        XCTAssertEqual(lex.correction("میکنم"), "می‌کنم")
        let english = Lexicon(language: .english)
        XCTAssertEqual(english.correction("Teh"), "The")
        XCTAssertEqual(english.suggestions("HE").first, "HELLO")
        XCTAssertLessThanOrEqual(english.suggestions("h").count, 3)
    }

    func testBundledWords() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/fa.txt")
        let data = try String(contentsOf: path, encoding: .utf8)
        XCTAssertEqual(Set(data.split(separator: "\n")).count, 24_000)
        let lex = Lexicon(language: .persian, dictionary: data)
        XCTAssertTrue(lex.suggestions("کتابخا").contains("کتابخانه"))
        XCTAssertTrue(lex.suggestions("سلا").contains("سلام"))
    }

    func testPersianRepairOnlySuggests() {
        let lex = Lexicon(language: .persian, dictionary: "کتابخانه")
        XCTAssertEqual(lex.suggestions("کتابخاهن").first, "کتابخانه")
        XCTAssertEqual(lex.suggestions("کتاببخانه").first, "کتابخانه")
        XCTAssertNil(lex.correction("کتابخاهن"))
        XCTAssertTrue(lex.suggestions("ناشناخته").isEmpty)
    }

    func testCustomLanguage() {
        XCTAssertNil(Language.custom(code: "foo@bar", name: "test", rtl: false, rows: ["x", "y", "z"]))
        XCTAssertNil(Language.custom(code: "de", name: "test", rtl: false, rows: ["x", "z"]))
        XCTAssertNil(Language.custom(code: "de", name: "test", rtl: false, rows: ["x", "a b", "z"]))
        XCTAssertNotNil(Language.custom(code: "it", name: "Italiano", rtl: false, rows: Language.english.rows))
    }

    func testNoCloudByDefault() throws {
        let initial = Preferences()
        XCTAssertFalse(initial.engine.remote)
        XCTAssertFalse(initial.correction)
        XCTAssertFalse(initial.directionMark)
        let data = try JSONEncoder().encode(initial)
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: data), initial)
    }

    func testEndpointValidation() {
        for invalid in [
            "http://localhost:9000/v1", "https://a:b@host/api", "https://x/api?key=t", "https://x/path#test",
            "file:///tmp/x", "https://hostname",
        ] {
            XCTAssertNil(Engine(id: "1", name: "x", kind: .chat, endpoint: invalid).destination)
        }
    }

    func testChat() throws {
        let engine = Engine(
            id: "1", name: "x", kind: .chat, endpoint: "https://example.org/v1/chat/completions", model: "test")
        let req = try Provider.request(engine: engine, key: "secret", text: "سلام", prompt: "Translate")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
        let body = try XCTUnwrap(req.httpBody)
        XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("secret"))
        let json = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        XCTAssertEqual((json?["messages"] as? [[String: String]])?.last?["content"], "سلام")
        let response = #"{"choices":[{"message":{"content":"Hello"}}]}"#
        XCTAssertEqual(try Provider.parse(Data(response.utf8), kind: .chat), "Hello")
    }

    func testAnthropic() throws {
        let engine = Engine(
            id: "2", name: "x", kind: .anthropic, endpoint: "https://example.org/messages", model: "test")
        let request = try Provider.request(engine: engine, key: "key", text: "hi", prompt: "fix")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "key")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let json = #"{"content":[{"text":"a"},{"text":"b"}]}"#
        XCTAssertEqual(try Provider.parse(Data(json.utf8), kind: .anthropic), "ab")
        XCTAssertThrowsError(try Provider.parse(Data("{}".utf8), kind: .chat))
        XCTAssertThrowsError(try Provider.parse(Data(count: 512001), kind: .chat))
    }

    func testTruncatedEditsCannotReplaceText() {
        let chat = #"{"choices":[{"finish_reason":"length","message":{"content":"half"}}]}"#
        let anthropic = #"{"stop_reason":"max_tokens","content":[{"text":"half"}]}"#
        XCTAssertThrowsError(try Provider.parse(Data(chat.utf8), kind: .chat))
        XCTAssertThrowsError(try Provider.parse(Data(anthropic.utf8), kind: .anthropic))
    }

    func testClips() {
        let now = Date()
        var items = Shelf.adding("abc", to: [], now: now)
        items[0].pinned = true
        for i in 0...40 { items = Shelf.adding(String(i), to: items, now: now) }
        XCTAssertEqual(items.count, 30)
        XCTAssertEqual(items.first?.text, "abc")
        XCTAssertEqual(Shelf.adding("40", to: items).count, 30)
        XCTAssertEqual(Shelf.visible(items, now: now.addingTimeInterval(3600)).map(\.text), ["abc"])
    }
}
