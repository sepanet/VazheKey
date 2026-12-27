import XCTest

@testable import VazheCore

// Emulate a host that only returns a small window around a UTF-16 caret.
@MainActor
private final class HostField {
    var id = UUID()
    var text: String
    var range: NSRange
    var window = 6
    var blocksMotion = false
    var secure = false
    var deletes = 0

    init(_ before: String, _ selection: String, _ after: String) {
        text = before + selection + after
        range = NSRange(location: before.utf16.count, length: selection.utf16.count)
    }

    var snapshot: EditAnchor? {
        guard !secure, let span = Range(range, in: text) else { return nil }
        return EditAnchor(
            document: id, selected: String(text[span]),
            before: String(text[..<span.lowerBound].suffix(window)),
            after: String(text[span.upperBound...].prefix(window)))
    }

    var editor: FieldEditor {
        FieldEditor(
            read: { self.snapshot },
            move: { step in
                guard !self.blocksMotion else { return }
                self.range = NSRange(
                    location: min(self.text.utf16.count, max(0, self.range.location + step)), length: 0)
            },
            delete: {
                self.deletes += 1
                guard let span = Range(self.range, in: self.text), span.lowerBound > self.text.startIndex else {
                    return
                }
                let at = self.text.index(before: span.lowerBound)
                self.range.location -= self.text[at..<span.lowerBound].utf16.count
                self.text.removeSubrange(at..<span.lowerBound)
            },
            insert: { output in
                guard let span = Range(self.range, in: self.text) else { return }
                self.text.replaceSubrange(span, with: output)
                self.range = NSRange(location: self.range.location + output.utf16.count, length: 0)
            })
    }
}

final class WritingToolsTests: XCTestCase {
    func testToolsAndLanguages() {
        XCTAssertFalse(EditAction.writingTools.contains(.translate))
        XCTAssertEqual(EditAction.writingTools[4], .friendly)
        XCTAssertEqual(EditAction.writingTools.count, 10)
        XCTAssertEqual(Set(EditAction.writingTools.map { $0.instruction(target: "") }).count, 10)
        let custom = Language(id: "xy", name: "نمونه", rtl: false, rows: [])
        let names = TranslationOptions.targets(languages: [.english, custom, custom])
        XCTAssertTrue(names.contains(custom.name))
        XCTAssertTrue(names.contains("فارسی"))
        XCTAssertEqual(names.count, Set(names).count)
    }

    func testTranslationOptionsReachOnlyTheChosenProvider() async throws {
        let engine = Engine(id: "text", name: "Custom", kind: .chat)
        var plan = EditingPlan(source: "سلام", preferred: engine, action: .translate)
        plan.target = "Français"
        plan.translation = TranslationOptions(register: .informal, tone: .humorous, length: .concise, localize: true)
        let value = try await plan.execute(
            source: "سلام", canConnect: true, persian: true,
            onDevice: { _, _ in
                XCTFail("No fallback")
                return ""
            },
            remote: { chosen, text, prompt in
                XCTAssertEqual(chosen, engine)
                XCTAssertEqual(text, "سلام")
                for term in ["Français", "informal", "humorous", "concise", "Localize idioms"] {
                    XCTAssertTrue(prompt.contains(term), term)
                }
                return "Salut !"
            })
        XCTAssertEqual(value, "Salut !")
        let instruction = EditAction.friendly.instruction(target: "English", options: plan.translation)
        XCTAssertTrue(instruction.contains("friendly"))
        XCTAssertFalse(instruction.contains("Localize idioms"))
        XCTAssertFalse(instruction.contains("Translate to"))
    }

    func testAllTranslationSettingsAffectPrompt() {
        let defaultText = TranslationOptions().instruction(target: "فارسی")
        XCTAssertFalse(defaultText.contains("Localize idioms"))
        for tone in TranslationOptions.Tone.allCases where tone != .original {
            XCTAssertNotEqual(defaultText, TranslationOptions(tone: tone).instruction(target: "فارسی"))
        }
        let other = TranslationOptions(register: .formal, tone: .serious, length: .expanded).instruction(
            target: "فارسی")
        XCTAssertTrue(other.contains("formal forms"))
        XCTAssertTrue(other.contains("serious"))
        XCTAssertTrue(other.contains("fuller"))
    }

    @MainActor
    func testFullTextWithClippedContextsAndEmoji() async throws {
        for (before, after) in [
            ("", "متن شروع"), ("آخرین کلمه", ""), ("سلام 👩🏻‍💻\nاین متن فارسی", " و کمی English است.\nپایان!"),
        ] {
            let field = HostField(before, "", after)
            let editor = field.editor
            let origin = field.range
            let source = try await editor.capture()
            XCTAssertEqual(source.text, before + after)
            XCTAssertTrue(source.whole)
            XCTAssertEqual(field.range, origin)
            let output = "تغییر جدید 🙂\nبا چند جمله."
            let changed = try await editor.apply(output, to: source)
            XCTAssertEqual(field.text, output)
            let entry = FieldChange(source: source, result: output)
            let restored = try await editor.replay(entry, step: .undo, at: changed)
            XCTAssertEqual(field.text, before + after)
            XCTAssertEqual(field.range, origin)
            _ = try await editor.replay(entry, step: .redo, at: restored)
            XCTAssertEqual(field.text, output)
        }
    }

    @MainActor
    func testSelectionUsesSingleInsertAndRestoresOnlyChangedSpan() async throws {
        let field = HostField("متن قبل ", "انتخاب خیلی طولانی", " و پس از آن")
        let original = field.text
        let editor = field.editor
        let source = try await editor.capture()
        XCTAssertEqual(source.text, "انتخاب خیلی طولانی")
        XCTAssertFalse(source.whole)
        let value = "کلامی دوستانه 😊"
        let entry = FieldChange(source: source, result: value)
        let changed = try await editor.apply(value, to: source)
        XCTAssertEqual(field.deletes, 0)
        XCTAssertEqual(field.text, "متن قبل کلامی دوستانه 😊 و پس از آن")
        let restored = try await editor.replay(entry, step: .undo, at: changed)
        XCTAssertEqual(field.text, original)
        _ = try await editor.replay(entry, step: .redo, at: restored)
        XCTAssertEqual(field.text, "متن قبل کلامی دوستانه 😊 و پس از آن")
    }

    @MainActor
    func testDelayedResultsRejectDifferentTextEvenBeyondVisibleWindow() async throws {
        let field = HostField("یک متن طولانی و چند کلمهٔ آخر", "", "")
        let source = try await field.editor.capture()
        field.text = field.text.replacingOccurrences(of: "یک", with: "دو")
        XCTAssertEqual(field.snapshot, source.origin)
        do {
            _ = try await field.editor.apply("متن جدید", to: source)
            XCTFail("Stale response")
        } catch FieldFailure.changed {}
        XCTAssertTrue(field.text.hasPrefix("دو متن"))
        XCTAssertEqual(field.deletes, 0)
    }

    @MainActor
    func testSelectionChangeAndDocumentSwitchRejectResultOrReplay() async throws {
        let field = HostField("a", "sample", "b")
        let source = try await field.editor.capture()
        field.range = NSRange(location: 1, length: 1)
        do {
            _ = try await field.editor.apply("hello", to: source)
            XCTFail("New selection")
        } catch FieldFailure.changed {}
        let changed = try await field.editor.apply("hello", to: field.editor.capture())
        field.id = UUID()
        do {
            _ = try await field.editor.replay(FieldChange(source: source, result: "hello"), step: .undo, at: changed)
            XCTFail("Wrong host")
        } catch FieldFailure.changed {}
        XCTAssertEqual(field.deletes, 0)
    }

    @MainActor
    func testEmptySecureUnavailableAndUnsupportedFieldsStayUntouched() async throws {
        let field = HostField("", "", "")
        do {
            _ = try await field.editor.capture()
            XCTFail()
        } catch EditError.empty {}
        field.secure = true
        do {
            _ = try await field.editor.capture()
            XCTFail()
        } catch FieldFailure.protected {}
        field.secure = false
        field.text = "a\u{fffc}"
        do {
            _ = try await field.editor.capture()
            XCTFail()
        } catch FieldFailure.limited {}
        field.blocksMotion = true
        field.text = "متن اول"
        do {
            _ = try await field.editor.capture()
            XCTFail()
        } catch FieldFailure.limited {}
        XCTAssertEqual(field.text, "متن اول")
        XCTAssertEqual(field.deletes, 0)
    }

    @MainActor
    func testFailureRestoresCaretWhenPartOfWindowIncludesAttachment() async throws {
        let field = HostField("متن \u{fffc} یک جمله بلند ", "", "ادامه")
        let caret = field.range
        do {
            _ = try await field.editor.capture()
            XCTFail()
        } catch FieldFailure.limited {}
        XCTAssertEqual(field.range, caret)
        XCTAssertEqual(field.deletes, 0)
    }

    @MainActor
    func testCancelledOrEmptyResultNeverDeletesOriginal() async throws {
        let field = HostField("چیزی ", "", "نوشتم")
        let source = try await field.editor.capture()
        do {
            _ = try await field.editor.apply("  ", to: source)
            XCTFail()
        } catch EditError.malformed {}
        let task = Task { @MainActor in try await field.editor.apply("تغییر", to: source) }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail()
        } catch is CancellationError {}
        XCTAssertEqual(field.text, "چیزی نوشتم")
        XCTAssertEqual(field.deletes, 0)
    }

    @MainActor
    func testUndoRejectsEditedPrefixAndPreservesCursor() async throws {
        let field = HostField("قبلی ", "کوتاه", " بعدی")
        let source = try await field.editor.capture()
        let value = "این نوشته خیلی طولانی‌تر است"
        let anchor = try await field.editor.apply(value, to: source)
        field.text = field.text.replacingOccurrences(of: "این", with: "اون")
        let caret = field.range
        let change = FieldChange(source: source, result: value)
        do {
            _ = try await field.editor.replay(change, step: .undo, at: anchor)
            XCTFail()
        } catch FieldFailure.changed {}
        XCTAssertEqual(field.range, caret)
        XCTAssertEqual(field.deletes, 0)
    }

    func testHistoryBranchesAndBounds() {
        var edits = EditHistory<Int>()
        for item in 1...14 { edits.record(item) }
        XCTAssertFalse(edits.canRedo)
        edits.commit(.undo)
        XCTAssertEqual(edits.next(.redo), 14)
        edits.commit(.redo)
        XCTAssertEqual(edits.next(.undo), 14)
        edits.commit(.undo)
        edits.record(15)
        XCTAssertFalse(edits.canRedo)
        for _ in 0..<10 { edits.commit(.undo) }
        XCTAssertFalse(edits.canUndo)
        XCTAssertEqual(edits.next(.redo), 5)
    }
}
