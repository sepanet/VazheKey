import XCTest

@testable import VazheCore

final class EditingPlanTests: XCTestCase {
    let chat = Engine(
        id: "editor", name: "Chat", kind: .chat, endpoint: Engine.openAIChat, model: Engine.suggestedChatModel)

    func testPersianTranslationOnlyCallsSelectedEngineOnce() async throws {
        var calls = 0
        var request = EditingPlan(source: "سلام", preferred: chat, action: .apply)
        XCTAssertTrue(request.target.isEmpty)
        request.target = "English"
        XCTAssertEqual(EditingPlan(source: "Hi", preferred: chat, action: .apply).target, "")
        let result = try await request.execute(
            source: "سلام", canConnect: true, persian: true,
            onDevice: { _, _ in
                XCTFail("Unexpected Apple call")
                return ""
            },
            remote: { engine, text, prompt in
                calls += 1
                XCTAssertEqual(engine, self.chat)
                XCTAssertEqual(text, "سلام")
                XCTAssertTrue(prompt.contains("translate the meaning into English."))
                return "Hello"
            })
        XCTAssertEqual(result, "Hello")
        XCTAssertEqual(calls, 1)
    }

    func testDefaultRulesCannotSilentlyReplaceAI() async throws {
        for action: EditAction? in [nil, .fix, .formal, .short, .apply] {
            let plan = EditingPlan(source: "سلام", preferred: .rules, action: action)
            XCTAssertNil(plan.engine)
            do {
                _ = try await plan.execute(
                    source: "سلام", canConnect: true, persian: true,
                    onDevice: { _, _ in
                        XCTFail()
                        return ""
                    },
                    remote: { _, _, _ in
                        XCTFail()
                        return ""
                    })
                XCTFail()
            } catch EditError.noEngine {}
        }
    }

    func testExplicitCleanupIsAlwaysLocal() async throws {
        let plan = EditingPlan(source: "مي روم", preferred: chat, action: .tidy)
        XCTAssertFalse(plan.online)
        let output = try await plan.execute(
            source: "مي روم", canConnect: false, persian: true,
            onDevice: { _, _ in
                XCTFail()
                return ""
            },
            remote: { _, _, _ in
                XCTFail()
                return ""
            })
        XCTAssertEqual(output, "می‌روم")
    }

    func testNoSilentRetryOnFailureOrUnchangedText() async throws {
        let local = EditingPlan(source: "سلام", preferred: .apple, action: .fix)
        do {
            _ = try await local.execute(
                source: "سلام", canConnect: true, persian: true, onDevice: { _, _ in throw EditError.unavailable },
                remote: { _, _, _ in
                    XCTFail()
                    return ""
                })
            XCTFail()
        } catch EditError.unavailable {}
        let cloud = EditingPlan(source: "سلام", preferred: chat, action: .formal)
        var calls = 0
        for allowed in [false, true] {
            do {
                _ = try await cloud.execute(
                    source: "سلام", canConnect: allowed, persian: true,
                    onDevice: { _, _ in
                        XCTFail()
                        return ""
                    },
                    remote: { _, text, _ in
                        calls += 1
                        return text
                    })
                XCTFail()
            } catch EditError.unchanged { XCTAssertTrue(allowed) } catch EditError.access { XCTAssertFalse(allowed) }
        }
        XCTAssertEqual(calls, 1)
    }

    func testCancelDiscardsResult() async throws {
        let cloud = EditingPlan(source: "سلام", preferred: chat, action: .formal)
        let request = Task {
            try await cloud.execute(
                source: "سلام", canConnect: true, persian: true,
                onDevice: { _, _ in
                    XCTFail()
                    return ""
                },
                remote: { _, _, _ in
                    withUnsafeCurrentTask { $0?.cancel() }
                    return "درود"
                })
        }
        do {
            _ = try await request.value
            XCTFail()
        } catch is CancellationError {}
    }

    func testContentPartsAndTruncatedReplies() throws {
        let parts =
            #"{"choices":[{"message":{"content":[{"type":"thinking","text":"omit"},{"type":"text","text":"سلام"},{"type":"text","text":"!"}]}}]}"#
        XCTAssertEqual(try Provider.parse(Data(parts.utf8), kind: .chat), "سلام!")
        let blocks = #"{"content":[{"type":"thinking","text":"omit"},{"type":"text","text":"درود"}]}"#
        XCTAssertEqual(try Provider.parse(Data(blocks.utf8), kind: .anthropic), "درود")
        XCTAssertThrowsError(
            try Provider.parse(
                Data(#"{"choices":[{"finish_reason":"length","message":{"content":"partial"}}]}"#.utf8), kind: .chat))
        XCTAssertThrowsError(try Provider.parse(Data(#"{"content":[]}"#.utf8), kind: .anthropic))
    }

    func testReplacementRequiresSameSelectionAndContext() {
        let id = UUID()
        let selected = EditAnchor(document: id, selected: "سلام", before: "A", after: "B")
        let caret = EditAnchor(document: id, selected: "", before: "A", after: "B")
        XCTAssertTrue(selected.permits(selected, source: "سلام", clipboard: false))
        XCTAssertFalse(selected.permits(caret, source: "سلام", clipboard: false))
        XCTAssertFalse(selected.permits(selected, source: "متن", clipboard: true))
        XCTAssertFalse(
            selected.permits(
                EditAnchor(document: UUID(), selected: "سلام", before: "A", after: "B"), source: "سلام",
                clipboard: false))
        XCTAssertFalse(
            selected.permits(
                EditAnchor(document: id, selected: "سلام", before: "C", after: "B"), source: "سلام", clipboard: false))
        XCTAssertTrue(caret.permits(caret, source: "سلام", clipboard: true))
        XCTAssertFalse(caret.permits(caret, source: "سلام", clipboard: false))
    }

    func testOpenAIKeepsEveryMessagePartAndDoesNotAnswer() throws {
        let input = "صبح بخیر،\nخبر دادی؟\n\nیک ساعت زودتر لازم است. خودم هم می‌توانم تماس بگیرم."
        let plan = try XCTUnwrap(TranslationSegments(source: input, engine: chat))
        let prompt = EditAction.friendly.instruction(target: "German")
        let request = try Provider.request(engine: chat, key: "", text: input, prompt: prompt, segments: plan)
        let object = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
        let format = try XCTUnwrap(object?["response_format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        let messages = try XCTUnwrap(object?["messages"] as? [[String: String]])
        XCTAssertTrue(messages[0]["content"]?.contains("Never answer") == true)
        let payload = Data(try XCTUnwrap(messages[1]["content"]).utf8)
        let parts = try XCTUnwrap(
            (try JSONSerialization.jsonObject(with: payload) as? [String: Any])?["segments"] as? [[String: Any]])
        XCTAssertEqual(
            parts.compactMap { $0["text"] as? String },
            ["صبح بخیر،", "خبر دادی؟", "یک ساعت زودتر لازم است.", "خودم هم می‌توانم تماس بگیرم."])
        let good =
            #"{"segments":[{"id":0,"text":"Guten Morgen,"},{"id":1,"text":"Hast du Bescheid gegeben?"},{"id":2,"text":"Eine Stunde früher ist nötig."},{"id":3,"text":"Ich kann auch selbst anrufen."}]}"#
        XCTAssertEqual(
            try plan.assemble(good),
            "Guten Morgen,\nHast du Bescheid gegeben?\n\nEine Stunde früher ist nötig. Ich kann auch selbst anrufen.")
        for invalid in [
            #"{"segments":[{"id":0,"text":"Guten Morgen,"},{"id":3,"text":"Ich kann auch selbst anrufen."}]}"#,
            good.replacingOccurrences(of: "Hast du Bescheid gegeben?", with: "Ja, natürlich."),
            good.replacingOccurrences(of: "Eine Stunde früher ist nötig.", with: " "),
            good.replacingOccurrences(of: #""id":1"#, with: #""id":2"#),
        ] { XCTAssertThrowsError(try plan.assemble(invalid)) }
        var compatible = chat
        compatible.endpoint = "https://example.org/v1/chat/completions"
        XCTAssertNil(TranslationSegments(source: input, engine: compatible))
        XCTAssertFalse(EditAction.summary.preserveContent)
        XCTAssertFalse(EditAction.bullets.preserveContent)
    }

    func testApplyAndFriendlyNeverCommitAnswerOrOmission() async throws {
        for action in [EditAction.apply, .friendly] {
            var plan = EditingPlan(source: "", preferred: chat, action: action)
            plan.target = "German"
            var calls = 0
            do {
                _ = try await plan.execute(
                    source: "صبح بخیر،\nبه دوستت گفتی؟\nخودم هم می‌توانم زنگ بزنم.", canConnect: true, persian: true,
                    onDevice: { _, _ in
                        XCTFail()
                        return ""
                    },
                    remote: { _, _, _ in
                        calls += 1
                        return "Guten Morgen, ich kann auch selbst anrufen."
                    })
                XCTFail("Missing question")
            } catch EditError.incomplete {}
            XCTAssertEqual(calls, 1)
        }
    }
}
