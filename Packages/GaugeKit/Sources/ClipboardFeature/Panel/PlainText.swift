import AppKit
import SwiftUI

/// A long text that scrolls, to read or to change. Nothing of it is replaced while the user types, such as quotation
/// marks: it may be code.
struct PlainText: NSViewRepresentable {
    let text: String
    /// What VoiceOver calls it.
    let label: String
    let isCode: Bool
    /// Gets the text after each change, and the keyboard goes here at once; nil for one that is only read.
    var onChange: ((String) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let view = TextView(frame: .zero)
        view.takesKeyboard = onChange != nil
        view.isEditable = onChange != nil
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.smartInsertDeleteEnabled = false
        view.font = isCode ? .monospacedSystemFont(ofSize: 12, weight: .regular) : .preferredFont(forTextStyle: .body)
        view.textColor = .labelColor
        view.backgroundColor = .textBackgroundColor
        view.textContainerInset = CGSize(width: onChange == nil ? 9 : 4, height: onChange == nil ? 10 : 7)
        view.isVerticallyResizable = true
        view.autoresizingMask = .width
        view.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel(label)
        view.string = text
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.delegate = context.coordinator
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.onChange = onChange
        // While it is edited, it has the text before anyone else.
        guard onChange == nil, let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: ((String) -> Void)?

        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView { onChange?(view.string) }
        }
    }

    private final class TextView: NSTextView, DialogField {
        var takesKeyboard = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if takesKeyboard { window?.makeFirstResponder(self) }
        }
    }
}
