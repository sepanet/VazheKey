import SwiftUI

struct Actions: View {
    @ObservedObject var board: Board

    var body: some View {
        let field = board.focus
        let selected = field?.selected ?? ""
        let sample = selected.isEmpty ? (field?.left ?? "") + (field?.right ?? "") : selected
        WritingTools(
            prefs: board.prefs, sample: sample, selected: !selected.isEmpty, canConnect: board.full,
            canUndo: board.documentEdits?.available(.undo, at: field) == true,
            canRedo: board.documentEdits?.available(.redo, at: field) == true,
            clipboard: { board.open(.clips) }, clearHistory: board.clearHistory,
            run: board.edit, history: board.replay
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

    func edit(_ plan: EditingPlan) async throws {
        defer { refresh() }
        let editor = fieldEditor
        let initialPane = pane
        guard let current = editor.read() else { throw FieldFailure.protected }
        if let focus, focus.document != current.document || focus.selected != current.selected {
            throw FieldFailure.changed
        }
        let automatic = try await PadSelection.select(in: editor, from: current)
        var inserted = false
        defer { if !inserted { automatic?.restore() } }
        let source: FieldSource
        if let automatic { source = automatic.source } else { source = try await editor.capture() }
        try Task.checkCancellation()
        guard pane == initialPane, current.document == source.origin.document,
            current.selected == source.origin.selected
        else { throw CancellationError() }
        let value = try await plan.process(source.text, allowed: owner?.hasFullAccess == true, persian: fa)
        try Task.checkCancellation()
        guard pane == initialPane else { throw CancellationError() }
        let position = try await editor.apply(value, to: automatic?.range ?? source)
        inserted = true
        guard pane == initialPane, !Task.isCancelled else { return }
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
        guard var cache = documentEdits, let item = cache.changes.next(step),
            cache.available(step, at: fieldEditor.read())
        else { throw FieldFailure.changed }
        let editor = fieldEditor
        let restored: EditAnchor
        if item.source.whole, let start = editor.read(),
            let selection = try await PadSelection.select(in: editor, from: start)
        {
            do {
                let expected = step == .undo ? item.result : item.source.text
                guard selection.source.text.utf8.elementsEqual(expected.utf8) else { throw FieldFailure.changed }
                restored = try await editor.apply(step == .undo ? item.source.text : item.result, to: selection.range)
            } catch {
                selection.restore()
                throw error
            }
        } else {
            restored = try await editor.replay(item, step: step, at: cache.position)
        }
        guard !Task.isCancelled, pane == .edit else { return }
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
