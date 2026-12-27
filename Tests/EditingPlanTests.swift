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
}
