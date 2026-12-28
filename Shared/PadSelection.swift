import Foundation

// Only opaque IDs and offsets pass through the app group. The text always
// travels via UITextDocumentProxy's normal selection, never via a shared file.
struct PadSelection: Codable {
    static let sessionKey = "active-pad"
    static let requestKey = "pad-request"
    static let replyKey = "pad-reply"

    let session: UUID
    let token: UUID
    let issued: Date
    let restore: Bool

    struct Reply: Codable {
        let token: UUID
        let length: Int
        let caret: Int
    }

    static var session: UUID? { Store.read(sessionKey, fallback: nil) }

    func sendRestore() {
        Store.write(PadSelection(session: session, token: token, issued: Date(), restore: true), Self.requestKey)
    }

    @MainActor
    static func select(in editor: FieldEditor, from start: EditAnchor) async throws -> AutomaticSelection? {
        guard start.selected.isEmpty, let session else { return nil }
        let request = Self(session: session, token: UUID(), issued: Date(), restore: false)
        guard Store.write(request, requestKey) else { return nil }
        var pending = true
        defer { if pending { request.sendRestore() } }
        for attempt in 0..<40 {
            try await Task.sleep(nanoseconds: 20_000_000)
            guard let now = editor.read(), now.document == start.document else { throw FieldFailure.changed }
            guard let reply: Reply = Store.read(replyKey, fallback: nil), reply.token == request.token else {
                // App focus and the directory observer can resume a few frames apart.
                if attempt == 8, Self.session == request.session, start.matches(now) {
                    Store.write(request, requestKey)
                }
                continue
            }
            if reply.length == 0 { throw EditError.empty }
            if reply.length < 0 { throw EditError.large }
            if now.selected.isEmpty { continue }
            let selection = try AutomaticSelection(
                start: start, active: now, length: reply.length, caret: reply.caret,
                restore: request.sendRestore)
            pending = false
            return selection
        }
        // If a stale session was left by a terminated app, use the normal
        // text proxy only when it is still at the original, unselected caret.
        guard let now = editor.read(), start.matches(now) else { throw FieldFailure.changed }
        return nil
    }
}
