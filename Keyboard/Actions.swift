import SwiftUI

struct Actions: View {
    @ObservedObject var board: Board

    var body: some View {
        let field = board.editOrigin(board.focus)
        let selected = field?.selected ?? ""
        let sample = selected.isEmpty ? (field?.left ?? "") + (field?.right ?? "") : selected
        WritingTools(
            prefs: board.prefs, sample: sample, selected: !selected.isEmpty, canConnect: board.full,
            canUndo: board.documentEdits?.available(.undo, at: field) == true,
            canRedo: board.documentEdits?.available(.redo, at: field) == true,
            clipboard: { board.open(.clips) }, clearHistory: board.clearHistory,
            run: board.edit, history: board.replay, scopeLabel: board.scopeLabel
        )
    }
}

extension Board {
    var fieldEditor: FieldEditor {
        FieldEditor(
            read: { [weak self] in
                guard let self, let proxy = self.proxy, proxy.isSecureTextEntry != true else { return nil }
                return self.editAnchor(proxy)
            },
            move: { [weak self] in self?.proxy?.adjustTextPosition(byCharacterOffset: $0) },
            delete: { [weak self] in self?.proxy?.deleteBackward() },
            insert: { [weak self] in self?.proxy?.insertText($0) })
    }

    var scopeLabel: String {
        if readingField { return "خواندن متن…" }
        guard let focus else { return "کادر در دسترس نیست" }
        if let preparedRange, preparedRange.range.origin.matches(focus) {
            return "کل متن · \(preparedRange.source.text.count) نویسه"
        }
        if !focus.selected.isEmpty { return "بخش انتخابی · \(focus.selected.count) نویسه" }
        if let fieldSummary, fieldSummary.origin.matches(focus) {
            return "کل متن · \(fieldSummary.count) نویسه"
        }
        return "بررسی هنگام اجرا"
    }

    // The host may have filled the field before the keyboard was loaded.
    // Probe the live proxy, independent of typing history. Never upload on open.
    func prepareRange() {
        let id = UUID()
        preparationID = id
        readingField = true
        preparingRange = Task { [weak self] in
            guard let self, self.preparationID == id else { return }
            defer {
                if self.preparationID == id {
                    self.readingField = false
                    self.refresh()
                }
            }
            let editor = self.fieldEditor
            guard let now = try? await editor.settledAnchor(), !Task.isCancelled,
                self.pane == .edit, now.selected.isEmpty,
                self.focus == nil || self.focus?.document == now.document
            else { return }
            if self.full, PadSelection.session != nil {
                do {
                    if let selection = try await PadSelection.select(in: editor, from: now) {
                        guard !Task.isCancelled, self.pane == .edit else {
                            selection.restore()
                            return
                        }
                        self.preparedRange = selection
                        return
                    }
                } catch { return }
            }
            guard let anchor = editor.read(), now.matches(anchor),
                let source = try? await editor.capture(), !Task.isCancelled, self.pane == .edit,
                source.whole, now.matches(source.origin)
            else { return }
            self.fieldSummary = (source.origin, source.text.count)
        }
    }

    func stopPreparingRange() {
        preparationID = UUID()
        readingField = false
        fieldSummary = nil
        preparingRange?.cancel()
        preparingRange = nil
        preparedRange?.restore()
        preparedRange = nil
    }

    func editOrigin(_ anchor: EditAnchor?) -> EditAnchor? {
        guard let anchor, let preparedRange, preparedRange.range.origin.matches(anchor) else { return anchor }
        return preparedRange.source.origin
    }

    private func takeRange(_ anchor: EditAnchor) -> AutomaticSelection? {
        defer {
            preparedRange = nil
            preparingRange = nil
        }
        guard let preparedRange, preparedRange.range.origin.matches(anchor) else { return nil }
        return preparedRange
    }

    func edit(_ plan: EditingPlan) async throws {
        defer { refresh() }
        let editor = fieldEditor
        let initialPane = pane
        await preparingRange?.value
        try Task.checkCancellation()
        guard let live = editor.read() else { throw FieldFailure.protected }
        guard pane == .edit, focus == nil || focus?.document == live.document else { throw FieldFailure.changed }
        // A selection notification may be one run loop behind the live proxy.
        // Snapshot the live selection for this tap, then revalidate on apply.
        if let focus, !focus.selected.isEmpty, live.selected.isEmpty, editOrigin(focus)?.selected.isEmpty == false {
            // Never silently expand a highlighted excerpt into an online whole-document edit.
            throw FieldFailure.changed
        }
        let current = editOrigin(live) ?? live
        var automatic = takeRange(live)
        if automatic == nil { automatic = try await PadSelection.select(in: editor, from: live) }
        var inserted = false
        defer { if !inserted { automatic?.restore() } }
        let source: FieldSource
        if let automatic { source = automatic.source } else { source = try await editor.capture() }
        try Task.checkCancellation()
        guard pane == initialPane, current.document == source.origin.document,
            current.selected == source.origin.selected
        else { throw CancellationError() }
        if source.whole { fieldSummary = (source.origin, source.text.count) }
        let value = try await plan.process(source.text, allowed: owner?.hasFullAccess == true, persian: fa)
        try Task.checkCancellation()
        guard pane == initialPane else { throw CancellationError() }
        let position = try await editor.apply(value, to: automatic?.range ?? source)
        inserted = true
        guard pane == initialPane, !Task.isCancelled else { return }
        fieldSummary = source.whole ? (position, value.count) : nil
        var cache = documentEdits ?? DocumentEdits(position: position, changes: EditHistory())
        if cache.position.document != position.document {
            cache.changes = EditHistory()
        } else if source.whole, let last = cache.changes.next(.undo), last.source.whole, last.result != source.text {
            cache.changes = EditHistory()
        }
        cache.position = position
        cache.changes.record(FieldChange(source: source, result: value))
        try remember(cache)
    }

    func replay(_ step: EditStep) async throws {
        defer { refresh() }
        await preparingRange?.value
        try Task.checkCancellation()
        guard pane == .edit, var cache = documentEdits, let item = cache.changes.next(step),
            let live = fieldEditor.read(), cache.available(step, at: editOrigin(live))
        else { throw FieldFailure.changed }
        let editor = fieldEditor
        let restored: EditAnchor
        var selection = takeRange(live)
        if selection == nil, item.source.whole {
            selection = try await PadSelection.select(in: editor, from: live)
        }
        if let selection, item.source.whole {
            do {
                let expected = step == .undo ? item.result : item.source.text
                guard selection.source.text.utf8.elementsEqual(expected.utf8) else { throw FieldFailure.changed }
                restored = try await editor.apply(step == .undo ? item.source.text : item.result, to: selection.range)
            } catch {
                selection.restore()
                throw error
            }
        } else {
            if let selection {
                selection.restore()
                for _ in 0..<32 {
                    if let anchor = editor.read(), selection.source.origin.matches(anchor) { break }
                    try await Task.sleep(nanoseconds: 20_000_000)
                }
            }
            restored = try await editor.replay(item, step: step, at: cache.position)
        }
        guard !Task.isCancelled, pane == .edit else { return }
        fieldSummary = item.source.whole ? (restored, step == .undo ? item.source.text.count : item.result.count) : nil
        cache.changes.commit(step)
        cache.position = restored
        try remember(cache)
    }

    private func remember(_ cache: DocumentEdits) throws {
        documentEdits = cache
        guard let files = EditFiles.local else { throw FieldFailure.storage }
        do { try files.save(cache) } catch { throw FieldFailure.storage }
    }

    func clearHistory() throws {
        guard let document = fieldEditor.read()?.document else { return }
        try EditFiles.local?.clear(document)
        documentEdits = nil
    }
}
