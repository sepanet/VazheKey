import Darwin
import UIKit

// Observe the app group only while this editor has focus. No timer, polling
// of the user's text, or storage of the draft is needed.
@MainActor
final class PadSelectionHost {
    private var observer: DispatchSourceFileSystemObject?
    private var session: UUID?
    private var pending: (token: UUID, caret: Int, text: String)?
    private var lastRequest: UUID?

    func begin(_ view: UITextView) {
        end()
        guard let directory = Store.folder else { return }
        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename], queue: .main)
        source.setEventHandler { [weak self, weak view] in
            Task { @MainActor in
                guard let self, let view else { return }
                self.handle(view)
            }
        }
        source.setCancelHandler { close(descriptor) }
        observer = source
        let id = UUID()
        session = id
        source.resume()
        Store.write(id, PadSelection.sessionKey)
    }

    func end() {
        observer?.cancel()
        observer = nil
        if let session, PadSelection.session == session {
            Store.remove(PadSelection.sessionKey)
            Store.remove(PadSelection.replyKey)
            Store.remove(PadSelection.requestKey)
        }
        session = nil
        pending = nil
    }

    func changed() { pending = nil }

    private func handle(_ view: UITextView) {
        guard let session, view.isFirstResponder,
            view.window?.windowScene?.activationState == .foregroundActive,
            view.markedTextRange == nil, !view.isSecureTextEntry,
            let request: PadSelection = Store.read(PadSelection.requestKey, fallback: nil),
            request.session == session, abs(request.issued.timeIntervalSinceNow) < 0.6
        else { return }
        if request.restore {
            guard let old = pending, old.token == request.token else { return }
            pending = nil
            if view.selectedRange == NSRange(location: 0, length: view.textStorage.length),
                view.text == old.text
            {
                view.selectedRange = NSRange(location: old.caret, length: 0)
            }
            return
        }
        guard request.token != lastRequest, view.selectedRange.length == 0 else { return }
        lastRequest = request.token
        let caret = view.selectedRange.location
        let text = view.text ?? ""
        let count = text.count > 8000 || text.utf8.count > 48000 ? -1 : text.utf16.count
        if count > 0 {
            pending = (request.token, caret, text)
            view.selectAll(nil)
            if view.selectedRange != NSRange(location: 0, length: count) {
                view.selectedRange = NSRange(location: 0, length: count)
            }
        }
        Store.write(PadSelection.Reply(token: request.token, length: count, caret: caret), PadSelection.replyKey)
    }
}
