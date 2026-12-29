import Foundation

enum EditStep { case undo, redo }

// Bounded undo for one document. The caller must validate the current document before
// moving a change between stacks. A failed operation never consumes an entry.
struct EditHistory<Entry> {
    private var past = [Entry]()
    private var future = [Entry]()
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    func next(_ step: EditStep) -> Entry? { step == .undo ? past.last : future.last }

    mutating func record(_ entry: Entry) {
        future.removeAll()
        past.append(entry)
        if past.count > 10 { past.removeFirst() }
    }

    mutating func commit(_ step: EditStep) {
        if step == .undo {
            if let entry = past.popLast() { future.append(entry) }
        } else if let entry = future.popLast() {
            past.append(entry)
        }
    }
}

extension EditHistory: Codable where Entry: Codable {}

enum FieldFailure: LocalizedError {
    case changed, limited, protected, notApplied, storage
    var errorDescription: String? {
        switch self {
        case .changed: return "متن، انتخاب یا محل نوشتن تغییر کرد. دوباره امتحان کنید."
        case .limited: return "مرز کل نوشته مشخص نشد. برای جلوگیری از تغییر ناقص، «انتخاب همه» را بزنید."
        case .protected: return "ویرایش این فیلد در دسترس نیست."
        case .storage: return "ذخیرهٔ تاریخچه روی دستگاه انجام نشد."
        case .notApplied: return "نتیجه در این فیلد قابل تأیید نیست. متن را بررسی کنید."
        }
    }
}

extension EditAnchor {
    var left: String { before ?? "" }
    var right: String { after ?? "" }

    func matches(_ other: EditAnchor) -> Bool {
        document == other.document && selected.utf8.elementsEqual(other.selected.utf8)
            && left.utf8.elementsEqual(other.left.utf8) && right.utf8.elementsEqual(other.right.utf8)
    }
}

struct FieldSource: Codable {
    let origin: EditAnchor
    let text: String
    let trailingUnits: Int
    var whole: Bool { origin.selected.isEmpty }
}

struct FieldChange: Codable {
    let source: FieldSource
    let result: String
}

// A cooperating editor can expose the whole document as a single selection.
// Check the exact UTF-16 length and both sides of the original caret before
// allowing the request. Keep the unselected origin for whole-document undo.
struct AutomaticSelection {
    let source: FieldSource
    let range: FieldSource
    let restore: () -> Void

    init(start: EditAnchor, active: EditAnchor, length: Int, caret: Int, restore: @escaping () -> Void) throws {
        let value = active.selected
        guard start.document == active.document, start.selected.isEmpty, !value.isEmpty,
            value.utf16.count == length, (0...length).contains(caret),
            let offset = Range(NSRange(location: caret, length: 0), in: value)?.lowerBound,
            value[..<offset].hasSuffix(start.left), value[offset...].hasPrefix(start.right)
        else { throw FieldFailure.changed }
        guard !value.contains("\u{fffc}") else { throw FieldFailure.limited }
        guard value.count <= 8000, value.utf8.count <= 48000 else { throw EditError.large }
        source = FieldSource(origin: start, text: value, trailingUnits: length - caret)
        range = FieldSource(origin: active, text: value, trailingUnits: 0)
        self.restore = restore
    }
}

// UITextDocumentProxy exposes a window on either side of the insertion point,
// not a range spanning the field. Read only on a user action, with bounded,
// verified cursor movements. The closures always refer to the current proxy.
@MainActor
struct FieldEditor {
    let read: () -> EditAnchor?
    let move: (Int) -> Void
    let delete: () -> Void
    let insert: (String) -> Void

    // After focus changes some hosts initially return nil or two blank windows.
    // Accept a nonempty sample only after the next frame agrees with it.
    func settledAnchor() async throws -> EditAnchor {
        var previous = read()
        for _ in 0..<18 {
            try await Task.sleep(nanoseconds: 20_000_000)
            let sample = read()
            if let sample, let previous, previous.matches(sample),
                !(sample.selected.isEmpty && sample.left.isEmpty && sample.right.isEmpty)
            {
                return sample
            }
            previous = sample
        }
        guard let previous else { throw FieldFailure.protected }
        return previous
    }

    private func current(_ id: UUID) throws -> EditAnchor {
        guard let value = read() else { throw FieldFailure.protected }
        guard value.document == id else { throw FieldFailure.changed }
        return value
    }

    // Some hosts ignore long jumps, especially across paragraphs. If the
    // original move was ignored, retry in smaller grapheme-safe steps using
    // only the visible side of the cursor. Never retry a changed selection.
    private func shifted(_ old: EditAnchor, by offset: Int, probing: Bool = false) async throws -> EditAnchor {
        do { return try await singleMove(old, by: offset, probing: probing) } catch FieldFailure.limited {
            guard !probing, abs(offset) > 1, try current(old.document).matches(old) else { throw FieldFailure.limited }
            let direction = offset > 0 ? 1 : -1
            var remaining = abs(offset)
            var cursor = old
            for _ in 0..<256 {
                let visible = direction > 0 ? cursor.right : cursor.left
                var piece = direction > 0 ? visible.prefix(8) : visible.suffix(8)
                while piece.utf16.count > remaining || piece.utf16.count == abs(offset) {
                    if direction > 0 { piece = piece.dropLast() } else { piece = piece.dropFirst() }
                }
                guard !piece.isEmpty || visible.isEmpty else { throw FieldFailure.limited }
                let units = max(1, piece.utf16.count)
                guard units <= remaining, units < abs(offset) else { throw FieldFailure.limited }
                cursor = try await singleMove(cursor, by: direction * units, probing: false)
                remaining -= units
                if remaining == 0 { return cursor }
            }
            throw FieldFailure.limited
        }
    }

    private func singleMove(_ old: EditAnchor, by offset: Int, probing: Bool) async throws -> EditAnchor {
        guard offset != 0 else { return old }
        guard try current(old.document).matches(old) else { throw FieldFailure.changed }
        move(offset)
        var new = try current(old.document)
        // Remote text views can lag several frames behind a cursor move.
        // Wait for a stable view instead of treating a transient blank as an edge.
        let delayed = old.matches(new) || (new.left.isEmpty && new.right.isEmpty)
        if delayed {
            let limit = probing ? 12 : 32
            for attempt in 0..<limit {
                // A move already sent to UIKit cannot be cancelled. Finish
                // observing it before the walk checks cancellation and rewinds.
                await Task { try? await Task.sleep(nanoseconds: 12_000_000) }.value
                let sample = try current(old.document)
                let stable = new.matches(sample) && !old.matches(sample)
                new = sample
                if stable && (!new.left.isEmpty || !new.right.isEmpty || attempt >= 5) { break }
            }
        }
        guard new.selected.isEmpty, probing || !old.matches(new) else { throw FieldFailure.limited }
        return new
    }

    // A remote editor can clamp an offset to a shorter distance. Reconcile
    // both sides of the caret before counting any characters as traversed.
    // Always consume complete graphemes, even when the host clips UTF-16.
    private func traversed(_ piece: Substring, to next: EditAnchor, forward: Bool) throws -> Substring {
        let mirror = forward ? next.left : next.right
        let ahead = forward ? next.right : next.left
        if mirror.isEmpty {
            guard piece.count == 1, piece.first?.isNewline == true else { throw FieldFailure.limited }
            return piece
        }
        let count = piece.count
        func matches(_ n: Int) -> Bool {
            let passed = forward ? piece.prefix(n) : piece.suffix(n)
            let rest = forward ? piece.dropFirst(n) : piece.dropLast(n)
            let overlap = min(n, mirror.count)
            let remaining = min(count - n, ahead.count)
            if !rest.isEmpty && remaining == 0 { return false }
            if forward {
                return passed.suffix(overlap) == mirror.suffix(overlap)
                    && rest.prefix(remaining) == ahead.prefix(remaining)
            }
            return passed.prefix(overlap) == mirror.prefix(overlap)
                && rest.suffix(remaining) == ahead.suffix(remaining)
        }
        if matches(count) { return piece }
        var actual: Int?
        for n in 1..<count where matches(n) {
            guard actual == nil else { throw FieldFailure.limited }
            actual = n
        }
        guard let actual else { throw FieldFailure.limited }
        return forward ? piece.prefix(actual) : piece.suffix(actual)
    }

    // Restore through the same visible windows used to read the document.
    // A single jump from the beginning to the end can stop at the first
    // newline in a paragraph-based editor, even when it reports success.
    private func navigate(_ start: EditAnchor, through text: Substring, forward: Bool) async throws -> EditAnchor {
        var cursor = start
        var rest = text
        for _ in 0..<512 {
            if rest.isEmpty { return cursor }
            let window = forward ? cursor.right : cursor.left
            let count = max(1, min(128, window.count))
            var piece = forward ? rest.prefix(count) : rest.suffix(count)
            if forward, let i = piece.firstIndex(where: \.isNewline) {
                piece = i == piece.startIndex ? piece.prefix(1) : piece[..<i]
            } else if !forward, let i = piece.lastIndex(where: \.isNewline) {
                let j = piece.index(after: i)
                piece = j == piece.endIndex ? piece.suffix(1) : piece[j...]
            }
            if window.isEmpty {
                guard piece.first?.isNewline == true else { throw FieldFailure.limited }
            } else {
                guard forward ? window.hasPrefix(piece) : window.hasSuffix(piece) else { throw FieldFailure.changed }
            }
            let newline = piece.count == 1 && piece.first?.isNewline == true
            let next = try await shifted(cursor, by: (forward ? 1 : -1) * piece.utf16.count, probing: newline)
            let crossed = try traversed(piece, to: next, forward: forward)
            rest = forward ? rest.dropFirst(crossed.count) : rest.dropLast(crossed.count)
            cursor = next
        }
        throw FieldFailure.limited
    }

    private func walk(_ start: EditAnchor, forward: Bool) async throws -> (String, EditAnchor) {
        var cursor = start
        var accumulated = ""
        do {
            for _ in 0..<512 {
                try Task.checkCancellation()
                var fragment = forward ? String(cursor.right.prefix(128)) : String(cursor.left.suffix(128))
                // Some editors include the line break only before the caret.
                // Cross it separately so the opposite window can omit it.
                if forward, let i = fragment.firstIndex(where: \.isNewline) {
                    fragment = i == fragment.startIndex ? String(fragment.prefix(1)) : String(fragment[..<i])
                } else if !forward, let i = fragment.lastIndex(where: \.isNewline) {
                    let next = fragment.index(after: i)
                    fragment = next == fragment.endIndex ? String(fragment.suffix(1)) : String(fragment[next...])
                }
                if fragment.isEmpty {
                    // A paragraph-only proxy reports an empty window at each line
                    // break. Probe a single UTF-16 unit before accepting the edge.
                    var next = try await shifted(cursor, by: forward ? 1 : -1, probing: true)
                    var breaks = 1
                    if cursor.left.isEmpty && cursor.right.isEmpty {
                        // Consecutive empty paragraphs have identical proxies.
                        // Continue only if content reappears within a short probe.
                        while next.matches(cursor) && breaks < 6 {
                            next = try await shifted(cursor, by: forward ? 1 : -1, probing: true)
                            breaks += 1
                        }
                    }
                    if next.matches(cursor) { return (accumulated, cursor) }
                    let mirror = forward ? next.left : next.right
                    let gap: String
                    if mirror.isEmpty {
                        gap = String(repeating: "\n", count: breaks)
                    } else {
                        gap = String(forward ? mirror.suffix(1) : mirror.prefix(1))
                        guard gap.utf16.count == 1, gap.first?.isNewline == true else {
                            _ = try? await shifted(next, by: forward ? -1 : 1)
                            throw FieldFailure.limited
                        }
                    }
                    guard accumulated.count + gap.count <= 8000 else { throw EditError.large }
                    accumulated = forward ? accumulated + gap : gap + accumulated
                    cursor = next
                    continue
                }
                guard fragment.count + accumulated.count <= 8000 else { throw EditError.large }
                guard !fragment.contains("\u{fffc}") else { throw FieldFailure.limited }
                let next = try await shifted(cursor, by: (forward ? 1 : -1) * fragment.utf16.count)
                let crossed = try traversed(fragment[...], to: next, forward: forward)
                accumulated = forward ? accumulated + crossed : crossed + accumulated
                cursor = next
            }
            throw FieldFailure.limited
        } catch {
            // Rewind only moves we verified, never an externally moved caret.
            _ = try? await navigate(cursor, through: accumulated[...], forward: !forward)
            throw error
        }
    }

    // Reading starts at the user's caret and returns there before any network
    // request. Re-read the full field before applying a delayed answer.
    private func whole(_ start: EditAnchor, replacing expected: String? = nil) async throws -> FieldSource {
        guard start.selected.isEmpty else { throw FieldFailure.changed }
        let (right, end) = try await walk(start, forward: true)
        let text: String
        let first: EditAnchor
        do {
            (text, first) = try await walk(end, forward: false)
        } catch {
            _ = try? await navigate(end, through: right[...], forward: false)
            throw error
        }
        guard text.hasSuffix(right), text.dropLast(right.count).hasSuffix(start.left),
            text.utf16.count >= right.utf16.count
        else { throw FieldFailure.limited }
        let accepted = expected?.utf8.elementsEqual(text.utf8) == true && !Task.isCancelled
        let path = accepted ? text[...] : text.dropLast(right.count)
        let last = try await navigate(first, through: path, forward: true)
        guard last.matches(accepted ? end : start) else { throw FieldFailure.changed }
        try Task.checkCancellation()
        if expected != nil && !accepted { throw FieldFailure.changed }
        return FieldSource(origin: start, text: text, trailingUnits: right.utf16.count)
    }

    func capture() async throws -> FieldSource {
        try Task.checkCancellation()
        guard let start = read() else { throw FieldFailure.protected }
        if !start.selected.isEmpty {
            guard !start.selected.contains("\u{fffc}") else { throw FieldFailure.limited }
            return FieldSource(origin: start, text: start.selected, trailingUnits: 0)
        }
        if start.left.isEmpty && start.right.isEmpty {
            let field = try await whole(start)
            guard !field.text.isEmpty else { throw EditError.empty }
            return field
        }
        return try await whole(start)
    }

    func apply(_ value: String, to source: FieldSource) async throws -> EditAnchor {
        let start = source.origin
        try Task.checkCancellation()
        guard try current(start.document).matches(start) else { throw FieldFailure.changed }
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            value.count <= 8000, !value.contains("\u{fffc}")
        else { throw EditError.malformed }
        if source.whole {
            _ = try await whole(start, replacing: source.text)
            try eraseSuffix(source.text, document: start.document)
        }
        // Inserting over an existing selection replaces just that range.
        insert(value)
        return try await verifiedInsertion(value, document: start.document)
    }

    func replay(_ change: FieldChange, step: EditStep, at expected: EditAnchor) async throws -> EditAnchor {
        try Task.checkCancellation()
        let original = change.source
        let id = original.origin.document
        let start = try current(id)
        guard expected.document == id, start.selected.isEmpty,
            original.whole || expected.matches(start)
        else { throw FieldFailure.changed }
        let old = step == .undo ? change.result : original.text
        let new = step == .undo ? original.text : change.result
        if original.whole {
            _ = try await whole(start, replacing: old)
        } else {
            // Validate the entire inserted span even if it exceeds the visible window.
            var remaining = old[...]
            var cursor = start
            do {
                for _ in 0..<160 {
                    if remaining.isEmpty { break }
                    try Task.checkCancellation()
                    let piece = cursor.left.suffix(remaining.count)
                    guard !piece.isEmpty, remaining.utf8.suffix(piece.utf8.count).elementsEqual(piece.utf8)
                    else { throw FieldFailure.changed }
                    cursor = try await shifted(cursor, by: -piece.utf16.count)
                    remaining = remaining.dropLast(piece.count)
                }
                guard remaining.isEmpty, cursor.left == original.origin.left else { throw FieldFailure.changed }
            } catch {
                _ = try? await shifted(cursor, by: old.utf16.count - remaining.utf16.count)
                throw error
            }
            guard try await shifted(cursor, by: old.utf16.count).matches(start) else { throw FieldFailure.changed }
        }
        try Task.checkCancellation()
        try eraseSuffix(old, document: id)
        insert(new)
        let end = try await verifiedInsertion(new, document: id)
        if original.whole && step == .undo && original.trailingUnits > 0 {
            let suffix = String(decoding: original.text.utf16.suffix(original.trailingUnits), as: UTF16.self)
            let restored = try await navigate(end, through: suffix[...], forward: false)
            guard restored.matches(original.origin) else { throw FieldFailure.notApplied }
            return restored
        }
        return end
    }

    private func eraseSuffix(_ text: String, document: UUID) throws {
        let end = try current(document)
        guard end.selected.isEmpty, endsWith(end, text) else { throw FieldFailure.changed }
        // No suspension or user event is allowed between deletion and insertion.
        for _ in text { delete() }
    }

    // After a verified walk to the end of a field, or an insertion, some
    // editors expose an empty left window on a final blank line.
    private func endsWith(_ end: EditAnchor, _ text: String) -> Bool {
        if end.left.isEmpty { return text.last?.isNewline == true }
        return end.left.hasSuffix(text) || text.hasSuffix(end.left)
    }

    private func verifiedInsertion(_ value: String, document: UUID) async throws -> EditAnchor {
        for attempt in 0...20 {
            let end = try current(document)
            if end.selected.isEmpty && endsWith(end, value) {
                return end
            }
            if attempt < 20 { try? await Task.sleep(nanoseconds: 15_000_000) }
        }
        throw FieldFailure.notApplied
    }
}
