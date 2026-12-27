import SwiftUI

struct Actions: View {
    @ObservedObject var board: Board

    var body: some View {
        let field = board.focus
        let selected = field?.selected ?? ""
        let sample = selected.isEmpty ? (field?.left ?? "") + (field?.right ?? "") : selected
        let matches = field.map { board.editPosition?.matches($0) == true } ?? false
        WritingTools(
            translating: board.pane == .translation, prefs: board.prefs, sample: sample,
            selected: !selected.isEmpty, canConnect: board.full,
            canUndo: matches && board.edits.canUndo, canRedo: matches && board.edits.canRedo,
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
        guard let focus, let current = editor.read(), current.matches(focus) else { throw FieldFailure.changed }
        let source = try await editor.capture()
        try Task.checkCancellation()
        guard pane == initialPane else { throw CancellationError() }
        let value = try await plan.process(source.text, allowed: owner?.hasFullAccess == true, persian: fa)
        try Task.checkCancellation()
        guard pane == initialPane else { throw CancellationError() }
        let position = try await editor.apply(value, to: source)
        guard pane == initialPane, !Task.isCancelled else { return }
        if editPosition?.matches(source.origin) != true { edits = EditHistory() }
        edits.record(FieldChange(source: source, result: value))
        editPosition = position
    }

    func replay(_ step: EditStep) async throws {
        defer { refresh() }
        guard let item = edits.next(step), let editPosition else { throw FieldFailure.changed }
        let restored = try await fieldEditor.replay(item, step: step, at: editPosition)
        guard !Task.isCancelled else { return }
        edits.commit(step)
        self.editPosition = restored
    }
}
