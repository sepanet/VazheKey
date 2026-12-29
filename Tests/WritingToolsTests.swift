import XCTest

@testable import VazheCore

// Emulate a host that only returns a small window around a UTF-16 caret.
@MainActor
private final class HostField {
    var id = UUID()
    var text: String
    var range: NSRange
    var window = 6
    var paragraphOnly = false
    var blocksMotion = false
    var maxJump = Int.max
    var clamp = Int.max
    var includesBreakBefore = false
    var secure = false
    var deletes = 0

    init(_ before: String, _ selection: String, _ after: String) {
        text = before + selection + after
        range = NSRange(location: before.utf16.count, length: selection.utf16.count)
    }

    var snapshot: EditAnchor? {
        guard !secure, let span = Range(range, in: text) else { return nil }
        let before = String(text[..<span.lowerBound].suffix(window))
        let after = String(text[span.upperBound...].prefix(window))
        return EditAnchor(
            document: id, selected: String(text[span]),
            before: includesBreakBefore && before.hasSuffix("\n")
                ? "\n" : paragraphOnly ? before.components(separatedBy: "\n").last : before,
            after: paragraphOnly ? after.components(separatedBy: "\n").first : after)
    }

    var editor: FieldEditor {
        FieldEditor(
            read: { self.snapshot },
            move: { step in
                guard !self.blocksMotion, abs(step) <= self.maxJump else { return }
                let step = max(-self.clamp, min(step, self.clamp))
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
    @MainActor
    func testAutomaticWholeSelectionUsesOneInsertionWithoutMovingCaret() async throws {
        for (before, after) in [
            ("Was ist hier los?", ""), ("Was ist ", "hier los?"), ("", "Was ist hier los?"),
            ("سلام 👩🏻‍💻\n", "Was ist hier los?\nخط پایانی"),
        ] {
            let field = HostField(before, "", after)
            field.blocksMotion = true
            let start = try XCTUnwrap(field.snapshot)
            let caret = field.range
            field.range = NSRange(location: 0, length: field.text.utf16.count)
            let all = try XCTUnwrap(field.snapshot)
            let selection = try AutomaticSelection(
                start: start, active: all, length: field.text.utf16.count,
                caret: caret.location, restore: { field.range = caret })
            XCTAssertTrue(selection.source.whole)
            XCTAssertEqual(selection.source.text, before + after)
            XCTAssertEqual(selection.source.trailingUnits, after.utf16.count)
            XCTAssertFalse(selection.range.whole)
            _ = try await field.editor.apply("اینجا چه خبر است؟", to: selection.range)
            XCTAssertEqual(field.text, "اینجا چه خبر است؟")
            XCTAssertEqual(field.deletes, 0)
        }
    }

    @MainActor
    func testAutomaticSelectionRejectsWrongFieldPartialTextOrChangedSelection() async throws {
        let field = HostField("Was ist hier los?", "", "")
        let start = try XCTUnwrap(field.snapshot)
        field.range = NSRange(location: 0, length: 17)
        let all = try XCTUnwrap(field.snapshot)
        XCTAssertThrowsError(try AutomaticSelection(start: start, active: all, length: 15, caret: 17, restore: {}))
        XCTAssertThrowsError(try AutomaticSelection(start: all, active: all, length: 17, caret: 17, restore: {}))
        XCTAssertThrowsError(try AutomaticSelection(start: start, active: all, length: 17, caret: 7, restore: {}))
        let other = EditAnchor(document: UUID(), selected: field.text, before: "", after: "")
        XCTAssertThrowsError(try AutomaticSelection(start: start, active: other, length: 17, caret: 17, restore: {}))
        let captured = try AutomaticSelection(start: start, active: all, length: 17, caret: 17, restore: {})
        field.range = NSRange(location: 0, length: 3)
        do {
            _ = try await field.editor.apply("اشتباه", to: captured.range)
            XCTFail("Selection changed")
        } catch FieldFailure.changed {}
        XCTAssertEqual(field.text, "Was ist hier los?")
    }

    @MainActor
    func testDelayedHostUpdatesDoNotTriggerBoundaryError() async throws {
        let field = HostField("Was ist hier los?", "", "")
        field.window = 64
        let actual = field.editor
        let delayed = FieldEditor(
            read: actual.read,
            move: { step in
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 110_000_000)
                    actual.move(step)
                }
            }, delete: actual.delete, insert: actual.insert)
        let source = try await delayed.capture()
        XCTAssertEqual(source.text, "Was ist hier los?")
        _ = try await delayed.apply("اینجا چه خبر است؟", to: source)
        XCTAssertEqual(field.text, "اینجا چه خبر است؟")
    }

    @MainActor
    func testPrefilledFieldWithClampedMovementAndNoTypingHistory() async throws {
        for (before, after) in [
            ("متن از قبل\nبخش میانی", "\nسطر آخر"),
            ("First paragraph\nSecond paragraph\nAnd the last line", ""),
            ("", "Ein bereits vorhandener Text"),
        ] {
            let field = HostField(before, "", after)
            field.paragraphOnly = true
            field.clamp = 3
            let original = field.range
            let editor = field.editor
            let source = try await editor.capture()
            XCTAssertEqual(source.text, before + after)
            XCTAssertEqual(field.range, original)
            XCTAssertEqual(field.deletes, 0)
            let result = "نتیجه"
            let end = try await editor.apply(result, to: source)
            XCTAssertEqual(field.text, result)
            _ = try await editor.replay(FieldChange(source: source, result: result), step: .undo, at: end)
            XCTAssertEqual(field.range, original)
            XCTAssertEqual(field.text, before + after)
        }
    }

    @MainActor
    func testDelayedInitialProxyResolvesBeforeReadingPrefilledText() async throws {
        let field = HostField("متن آماده", "", "")
        let actual = field.editor
        var samples = 0
        let editor = FieldEditor(
            read: {
                samples += 1
                if samples == 1 { return nil }
                if samples < 5 { return EditAnchor(document: field.id, selected: "", before: nil, after: nil) }
                return actual.read()
            }, move: actual.move, delete: actual.delete, insert: actual.insert)
        let anchor = try await editor.settledAnchor()
        XCTAssertEqual(anchor, field.snapshot)
        XCTAssertGreaterThanOrEqual(samples, 6)
        XCTAssertEqual(field.deletes, 0)
    }

    @MainActor
    func testCancellingScanRestoresDelayedCaretWithoutWriting() async throws {
        let field = HostField("first", "", " last")
        let caret = field.range
        let actual = field.editor
        let editor = FieldEditor(
            read: actual.read,
            move: { step in
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 45_000_000)
                    actual.move(step)
                }
            }, delete: actual.delete, insert: actual.insert)
        let scan = Task { try await editor.capture() }
        try await Task.sleep(nanoseconds: 20_000_000)
        scan.cancel()
        do {
            _ = try await scan.value
            XCTFail("Cancelled")
        } catch is CancellationError {}
        XCTAssertEqual(field.range, caret)
        XCTAssertEqual(field.deletes, 0)
        XCTAssertEqual(field.text, "first last")
    }

    func testToolsAndLanguages() {
        XCTAssertFalse(EditAction.writingTools.contains(.apply))
        XCTAssertEqual(EditAction.writingTools[4], .friendly)
        XCTAssertEqual(EditAction.writingTools.count, 10)
        XCTAssertEqual(Set(EditAction.writingTools.map { $0.instruction(target: "") }).count, 10)
        let custom = Language(id: "xy", name: "نمونه", rtl: false, rows: [])
        let names = OutputLanguage.catalog([.english, custom]).map(\.id)
        XCTAssertTrue(names.contains(custom.id))
        XCTAssertTrue(names.contains("fa"))
        XCTAssertEqual(names.count, Set(names).count)
    }

    func testTranslationOptionsReachOnlyTheChosenProvider() async throws {
        let engine = Engine(id: "text", name: "Custom", kind: .chat)
        var plan = EditingPlan(source: "سلام", preferred: engine, action: .apply)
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
        XCTAssertTrue(instruction.contains("Localize idioms"))
        XCTAssertTrue(instruction.contains("Output language: English"))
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

    @MainActor
    func testReopenedParagraphProxyReadsWholeFieldFromLastLine() async throws {
        for (left, right) in [
            ("خط اول\nخط دوم\nخط آخر", ""), ("خط اول\n\nخط دوم", "\nانتها"),
            ("خط اول\n", "خط بعدی\nسوم"), ("", "Hello 🙂\nسلام\nپایان"),
            ("زبان اصلی\n", "\nخط آخر"), ("خط اول\nخط دوم\n", ""), ("اول\n\n\nآخر", ""),
        ] {
            let field = HostField(left, "", right)
            field.paragraphOnly = true
            let initial = field.range
            let source = try await field.editor.capture()
            XCTAssertEqual(source.text, left + right)
            XCTAssertEqual(field.range, initial)
            let result = "سطر تازه\nخط دیگر"
            let after = try await field.editor.apply(result, to: source)
            XCTAssertEqual(field.text, result)
            _ = try await field.editor.replay(FieldChange(source: source, result: result), step: .undo, at: after)
            XCTAssertEqual(field.text, left + right)
        }
    }

    @MainActor
    func testStoredEditsSurviveRestartAndRepositionButStayInTheCorrectDocument() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = EditFiles(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let field = HostField("اولین متن", "", "")
        var cache = DocumentEdits(position: try XCTUnwrap(field.snapshot), changes: EditHistory())
        for result in ["اول", "دوم", "سوم", "چهارم"] {
            let source = try await field.editor.capture()
            cache.position = try await field.editor.apply(result, to: source)
            cache.changes.record(FieldChange(source: source, result: result))
            try store.save(cache)
        }
        let other = HostField("چهارم", "", "")
        XCTAssertNil(store.read(other.id))
        XCTAssertFalse(cache.available(.undo, at: other.snapshot))
        field.range = NSRange(location: 1, length: 0)
        let reopened = EditFiles(directory: folder)
        for word in ["سوم", "دوم", "اول"] {
            var loaded = try XCTUnwrap(reopened.read(field.id))
            XCTAssertTrue(loaded.available(.undo, at: field.snapshot))
            let change = try XCTUnwrap(loaded.changes.next(.undo))
            loaded.position = try await field.editor.replay(change, step: .undo, at: loaded.position)
            loaded.changes.commit(.undo)
            try reopened.save(loaded)
            XCTAssertEqual(field.text, word)
        }
        let loaded = try XCTUnwrap(reopened.read(field.id))
        let redo = try XCTUnwrap(loaded.changes.next(.redo))
        _ = try await field.editor.replay(redo, step: .redo, at: loaded.position)
        XCTAssertEqual(field.text, "دوم")
        try store.clear(field.id)
        XCTAssertNil(store.read(field.id))
    }

    func testOnlyEightEditedFieldsAreRetained() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = EditFiles(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fields = (1...9).map { _ in UUID() }
        for id in fields {
            let anchor = EditAnchor(document: id, selected: "", before: "a", after: "")
            try store.save(DocumentEdits(position: anchor, changes: EditHistory()))
        }
        XCTAssertNil(store.read(fields[0]))
        XCTAssertTrue(fields.dropFirst().allSatisfy { store.read($0) != nil })
    }

    func testWorkspaceHistoryIsSeparateAndCanBeDeleted() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = EditFiles(directory: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        var workspace = WorkspaceEdits()
        workspace.changes.record(WorkspaceChange(before: "before", after: "after"))
        try files.saveWorkspace(workspace)
        XCTAssertEqual(files.workspace?.text, "after")
        workspace.changes.commit(.undo)
        try files.saveWorkspace(workspace)
        XCTAssertEqual(files.workspace?.text, "before")
        try files.saveWorkspace(nil)
        XCTAssertNil(files.workspace)
    }

    func testPersistencePinningAndBilingualSearch() throws {
        var settings = WritingPreferences()
        settings.choose("fa")
        settings.choose("de")
        settings.pin("en")
        settings.pin("fa")
        settings.style = TranslationOptions(register: .informal, tone: .friendly, length: .concise, localize: true)
        let data = try JSONEncoder().encode(settings)
        let saved = try JSONDecoder().decode(WritingPreferences.self, from: data)
        XCTAssertEqual(settings, saved)
        let catalog = OutputLanguage.catalog([.persian, .english])
        XCTAssertGreaterThan(catalog.count, 100)
        XCTAssertEqual(catalog.first { $0.id == "de" }?.instructionName, "German")
        let groups = saved.groups(catalog, search: "")
        XCTAssertEqual(groups.first?.languages.map(\.id), ["fa", "en"])
        XCTAssertEqual(groups[1].languages.first?.id, "de")
        let codes = groups.flatMap(\.languages).map(\.id)
        XCTAssertEqual(Set(codes).count, codes.count)
        XCTAssertEqual(codes.count, catalog.count)
        for input in ["آلمانی", "German", "Deutsch"] {
            XCTAssertTrue(saved.groups(catalog, search: input).flatMap(\.languages).contains { $0.id == "de" })
        }
        settings.pin("en")
        XCTAssertEqual(settings.pins, ["fa"])
        settings.choose("")
        XCTAssertEqual(settings.language, "")
    }

    func testOneLanguagePlanForEveryAIAction() {
        for action in EditAction.writingTools + [.apply] where action != .tidy {
            let prompt = action.instruction(target: "German")
            XCTAssertTrue(prompt.contains("Output language: German"))
            XCTAssertTrue(prompt.contains("already in German"))
            XCTAssertTrue(prompt.contains("Detect the input language"))
            XCTAssertTrue(action.instruction(target: "").contains("Keep the original language"))
        }
        let same = EditAction.friendly.instruction(target: "German", sameLanguage: true)
        XCTAssertTrue(same.contains("already in German"))
        XCTAssertFalse(same.contains("translate the meaning"))
        let friendly = EditAction.friendly.instruction(target: "German", options: TranslationOptions(tone: .serious))
        XCTAssertTrue(friendly.contains("friendly"))
        XCTAssertFalse(friendly.contains("serious"))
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

    @MainActor
    func testAsymmetricNewlineWindowsAndLimitedCursorJumps() async throws {
        let start = "یک متن با سه خط\nیک پرسش؟\nسطر آخر"
        let field = HostField(start, "", "")
        field.window = 64
        field.maxJump = 8
        field.paragraphOnly = true
        field.includesBreakBefore = true
        let original = field.range
        let editor = field.editor
        let source = try await editor.capture()
        XCTAssertEqual(source.text, start)
        XCTAssertEqual(field.range, original)
        _ = try await editor.apply("یک\nدو؟\nسه", to: source)
        XCTAssertEqual(field.text, "یک\nدو؟\nسه")
    }
}
