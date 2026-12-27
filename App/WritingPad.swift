import SwiftUI
import UIKit

// The paragraph direction and the visual alignment must both change, even on
// phones whose system UI is in English. Selection offsets are UIKit UTF-16 offsets.
struct WritingPad: UIViewRepresentable {
    @Binding var text: String
    @Binding var selection: NSRange?
    @Binding var focused: Bool
    var forceRTL: Bool?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = .label
        view.accessibilityLabel = "ویرایشگر"
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard view.markedTextRange == nil else { return }
        coordinator.updating = true
        defer { coordinator.updating = false }
        if view.text != text {
            view.text = text
            view.selectedRange = NSRange(location: text.utf16.count, length: 0)
            coordinator.applied = nil
        }
        coordinator.align(view)
        if !focused && view.isFirstResponder { view.resignFirstResponder() }
    }

    static func dismantleUIView(_ uiView: UITextView, coordinator: Coordinator) {
        coordinator.host.end()
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        let host = PadSelectionHost()
        var parent: WritingPad
        var updating = false
        var applied: Bool?
        init(_ value: WritingPad) { parent = value }

        func align(_ view: UITextView) {
            let rtl = parent.forceRTL ?? Writing.rtl(view.text ?? "", fallback: true)
            guard applied != rtl else { return }
            applied = rtl
            let range = view.selectedRange
            let paragraph = NSMutableParagraphStyle()
            paragraph.baseWritingDirection = rtl ? .rightToLeft : .leftToRight
            paragraph.alignment = rtl ? .right : .left
            view.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
            view.textAlignment = paragraph.alignment
            view.textStorage.addAttribute(
                .paragraphStyle, value: paragraph,
                range: NSRange(location: 0, length: view.textStorage.length))
            view.selectedRange = range
            view.typingAttributes[.paragraphStyle] = paragraph
        }

        func textViewDidChange(_ view: UITextView) {
            guard !updating else { return }
            host.changed()
            parent.text = view.text
            if view.markedTextRange == nil { align(view) }
        }

        func textViewDidChangeSelection(_ view: UITextView) {
            guard !updating else { return }
            parent.selection = view.selectedRange
        }

        func textViewDidBeginEditing(_ view: UITextView) {
            host.begin(view)
            parent.focused = true
        }
        func textViewDidEndEditing(_ view: UITextView) {
            host.end()
            if !updating { parent.focused = false }
        }
    }
}
