import XCTest

@testable import VazheCore

final class InteractionTests: XCTestCase {
    let openAI = SpeechServer(name: "OpenAI", endpoint: SpeechServer.openAIURL, model: SpeechServer.fileModel)
    private func dictionary(_ language: Language) throws -> Lexicon {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/\(language.id).txt")
        return Lexicon(language: language, dictionary: try String(contentsOf: url, encoding: .utf8))
    }
    func testPersianLayoutsAndMigration() throws {
        let prefs = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(Preferences()))
        XCTAssertEqual(prefs.layout, .mobile)
        XCTAssertTrue(prefs.swipe)
        XCTAssertEqual(prefs.layout.rows, ["ضصقفغعهخحجچ", "شسیبلاتنمکگ", "ظطژزرذدپوث"])
        XCTAssertEqual(prefs.idleSeconds, 180)
        for option in PersianLayout.allCases {
            let grid = GlideGrid(rows: option.rows, hasShift: !option.fullRows)
            for letter in "ابپتثجچحخدذرزژسشصضطظعغفقکگلمنوهیآ" {
                XCTAssertNotNil(grid.positions[letter], "\(letter) / \(option)")
            }
        }
    }

    func testSwipeInFullPersianDictionary() throws {
        let lex = try dictionary(.persian)
        for layout in PersianLayout.allCases {
            let grid = GlideGrid(rows: layout.rows, hasShift: !layout.fullRows)
            for word in ["سلام", "ممنون", "خوبی", "خداحافظ", "تهران", "صبح", "کتاب", "می‌خوام"] {
                let samples = try XCTUnwrap(grid.trace(word))
                var path = [samples[0]]
                for (a, b) in zip(samples, samples.dropFirst()) {
                    for i in 1...8 {
                        let t = CGFloat(i) / 8
                        path.append(CGPoint(x: a.x + (b.x - a.x) * t + 0.07, y: a.y + (b.y - a.y) * t - 0.09))
                    }
                }
                let choices = lex.glide(path, grid: grid)
                XCTAssertEqual(choices.first, word, "\(layout) \(word) \(choices)")
            }
        }
    }

    func testRepeatedKeyAndStationaryFinger() throws {
        let english = try dictionary(.english)
        let grid = GlideGrid(rows: Language.english.rows, hasShift: true)
        XCTAssertEqual(english.glide(try XCTUnwrap(grid.trace("hello")), grid: grid).first, "hello")
        XCTAssertTrue(english.glide([.zero, .zero], grid: grid).isEmpty)
        XCTAssertEqual(grid.trace("hello"), grid.trace("helo"))
    }

    func testSpaceDragChangesOnlyNewSteps() {
        var rtl = CursorMotion()
        XCTAssertEqual(rtl.steps(horizontal: 7, rtl: true), 0)
        XCTAssertEqual(rtl.steps(horizontal: 24, rtl: true), -2)
        XCTAssertEqual(rtl.steps(horizontal: 25, rtl: true), 0)
        XCTAssertEqual(rtl.steps(horizontal: -12, rtl: true), 3)
        var ltr = CursorMotion()
        XCTAssertEqual(ltr.steps(horizontal: 24, rtl: false), 2)
    }

    func testLaunchExpiresAndDoesNotSwitchProviders() throws {
        let time = Date()
        let launch = MicLaunch(server: openAI, now: time)
        let stored = try JSONDecoder().decode(MicLaunch.self, from: JSONEncoder().encode(launch))
        XCTAssertTrue(stored.valid(for: openAI, at: time.addingTimeInterval(44)))
        XCTAssertFalse(stored.valid(for: openAI, at: time.addingTimeInterval(45)))
        XCTAssertFalse(stored.valid(for: openAI, at: time.addingTimeInterval(-1)))
        XCTAssertFalse(stored.valid(for: nil, at: time))
        var live = openAI
        live.model = SpeechServer.liveModel
        XCTAssertFalse(stored.valid(for: live, at: time))
        XCTAssertTrue(MicLaunch(server: nil, now: time).valid(for: nil, at: time))
    }

    func testOpenAIFileModelAndContext() throws {
        var server = openAI
        XCTAssertEqual(server.choices.first?.id, SpeechServer.fileModel)
        server.context = "  واژه، فارسی  "
        let req = try SpeechAPI.request(
            server: server, key: "dummy", language: "fa", samples: Array(repeating: 0, count: 2000))
        let body = String(decoding: try XCTUnwrap(req.httpBody), as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"languages[]\"\r\n\r\nfa"))
        XCTAssertFalse(body.contains("name=\"language\""))
        XCTAssertTrue(body.contains("name=\"prompt\"\r\n\r\nواژه، فارسی\r\n"))
        server.model = SpeechServer.liveModel
        XCTAssertThrowsError(
            try SpeechAPI.request(
                server: server, key: "dummy", language: "fa", samples: Array(repeating: 0, count: 2000)))
        server.endpoint = "https://my.example/v1/audio/transcriptions"
        XCTAssertTrue(server.choices.isEmpty)
        XCTAssertNil(server.contextHint)
        XCTAssertThrowsError(try LiveSpeech.settings(server: server, language: "fa"))
    }

    func testRealtimeStartDeltasAndFinalCorrection() throws {
        var live = openAI
        live.model = SpeechServer.liveModel
        let config = try LiveSpeech.settings(server: live, language: "fa")
        XCTAssertTrue(config.contains("\"languages\":[\"fa\"]"))
        XCTAssertTrue(config.contains("\"rate\":24000"))
        XCTAssertTrue(config.contains("\"turn_detection\":null"))
        let auto = try LiveSpeech.settings(server: live, language: "auto")
        XCTAssertFalse(auto.contains("\"languages\""))
        var state = LiveSpeech.Transcript()
        try state.receive(
            Data(
                #"{"type":"session.updated","session":{"type":"transcription","audio":{"input":{"transcription":{"model":"gpt-live-transcribe"}}}}}"#
                    .utf8))
        XCTAssertTrue(state.ready)
        for word in ["سلام", " دنیا"] {
            try state.receive(
                Data(
                    #"{"type":"conversation.item.input_audio_transcription.delta","item_id":"a","delta":"\#(word)"}"#
                        .utf8))
        }
        XCTAssertEqual(state.text, "سلام دنیا")
        try state.receive(
            Data(
                #"{"type":"conversation.item.input_audio_transcription.completed","item_id":"a","transcript":"سلام دنیا!"}"#
                    .utf8))
        XCTAssertNil(state.final)
        try state.receive(Data(#"{"type":"input_audio_buffer.committed","item_id":"a"}"#.utf8))
        XCTAssertEqual(state.final, "سلام دنیا!")
        XCTAssertThrowsError(
            try state.receive(
                Data(#"{"type":"conversation.item.input_audio_transcription.delta","item_id":"b","delta":"new"}"#.utf8))
        )
        XCTAssertThrowsError(try state.receive(Data(#"{"type":"error","error":{"code":"invalid_api_key"}}"#.utf8)))
    }
}
