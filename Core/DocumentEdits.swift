import Foundation

struct DocumentEdits: Codable {
    var position: EditAnchor
    var changes: EditHistory<FieldChange>

    // A re-opened editor may restore a different caret. This only enables the
    // arrows; replay always re-reads the complete text before any deletion.
    func available(_ step: EditStep, at current: EditAnchor?) -> Bool {
        guard let current, current.document == position.document, current.selected.isEmpty,
            let change = changes.next(step), change.source.origin.document == current.document
        else { return false }
        if position.matches(current) { return true }
        guard change.source.whole else { return false }
        let expected = step == .undo ? change.result : change.source.text
        let window = current.left + current.right
        return !window.isEmpty && expected.contains(window)
    }
}

struct WorkspaceChange: Codable {
    let before: String
    let after: String
}

struct WorkspaceEdits: Codable {
    var changes = EditHistory<WorkspaceChange>()
    var text: String { changes.next(.undo)?.after ?? changes.next(.redo)?.before ?? "" }
}
