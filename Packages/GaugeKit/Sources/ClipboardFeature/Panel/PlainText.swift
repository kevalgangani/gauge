import AppKit
import SwiftUI

/// A long text that scrolls, to read or to change. Nothing of it is replaced while the user types, such as quotation
/// marks: it may be code.
struct PlainText: NSViewRepresentable {
    /// The corners of one that is changed, as those of a large text field.
    static let radius: CGFloat = 7
    /// Around a text that is only read.
    static let readingInset = CGSize(width: 9, height: 10)

    static func font(isCode: Bool) -> NSFont {
        isCode ? .monospacedSystemFont(ofSize: 12, weight: .regular) : .preferredFont(forTextStyle: .body)
    }

    let text: String
    /// What VoiceOver calls it.
    let label: String
    let isCode: Bool
    /// Whether it can only be read for now.
    var isLocked = false
    /// Runs when something isn't taken, as the text would be too long with it.
    var onTooLong: () -> Void = {}
    /// Gets the text after each change, and the keyboard goes here at once; nil for one that is only read.
    var onChange: ((String) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(undo: UndoManager()) }

    func makeNSView(context: Context) -> NSScrollView {
        // The newer layout takes many times as long for a long line, and never ends with some.
        let view = TextView(usingTextLayoutManager: false)
        view.layoutManager?.allowsNonContiguousLayout = true
        view.takesKeyboard = onChange != nil
        view.isEditable = onChange != nil
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.smartInsertDeleteEnabled = false
        view.font = Self.font(isCode: isCode)
        view.textColor = .labelColor
        view.backgroundColor = .textBackgroundColor
        view.textContainerInset = onChange == nil ? Self.readingInset : CGSize(width: 4, height: 7)
        view.isVerticallyResizable = true
        view.autoresizingMask = .width
        view.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel(label)
        view.string = text
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.delegate = context.coordinator
        let scroll = onChange == nil ? NSScrollView() : RingedScrollView()
        if onChange != nil {
            scroll.focusRingType = .exterior
            scroll.drawsBackground = false
        }
        scroll.hasVerticalScroller = true
        // A text with a bar that hides itself must not take the keyboard in `viewDidMoveToWindow`, as one that is
        // edited does: AppKit can then lay it out forever. With the bar gone it is wider, is laid out again and too
        // tall, and with the bar there it is narrower, and not that tall yet.
        scroll.autohidesScrollers = onChange == nil
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        (context.coordinator.onChange, context.coordinator.onTooLong) = (onChange, onTooLong)
        if onChange != nil { (scroll.documentView as? NSTextView)?.isEditable = !isLocked }
        // While it is edited, it has the text before anyone else.
        guard onChange == nil, let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: ((String) -> Void)?
        var onTooLong: () -> Void = {}
        /// Its own, which goes with it. That of the window would keep what was typed.
        private let undo: UndoManager

        init(undo: UndoManager) { self.undo = undo }

        func undoManager(for view: NSTextView) -> UndoManager? { undo }

        func textView(
            _ view: NSTextView, shouldChangeTextIn place: NSRange, replacementString new: String?
        ) -> Bool {
            // Only its looks change.
            guard let new, let text = view.textStorage?.mutableString else { return true }
            if TextLimit.fits(new, in: text, at: place) { return true }
            onTooLong()
            return false
        }

        func textDidChange(_ notification: Notification) {
            guard let onChange, let view = notification.object as? NSTextView else { return }
            // Comparing a long text as the view has it with what it was before takes a second.
            let data = (view.string as NSString).data(using: String.Encoding.utf8.rawValue)
            // Nil with half a character in it.
            onChange(data.flatMap { String(bytes: $0, encoding: .utf8) } ?? view.string)
        }
    }

    /// Has the system's ring around it while the text in it has the keyboard, as a text field does. macOS draws it, so
    /// it is gone when another window is used.
    private final class RingedScrollView: NSScrollView {
        override var focusRingMaskBounds: NSRect { bounds }
        override func drawFocusRingMask() {
            NSBezierPath(roundedRect: bounds, xRadius: PlainText.radius, yRadius: PlainText.radius).fill()
        }

        /// Only what is inside has round corners, as the ring lies around it. A scroll bar with room of its own has
        /// those on its side.
        override func tile() {
            super.tile()
            let sides: [CACornerMask] = [
                [.layerMinXMinYCorner, .layerMinXMaxYCorner], [.layerMaxXMinYCorner, .layerMaxXMaxYCorner],
            ]
            guard let bar = verticalScroller, scrollerStyle == .legacy, !bar.isHidden, bar.superview != nil else {
                return round(contentView, sides[0].union(sides[1]))
            }
            let isLeft = bar.frame.midX < contentView.frame.midX
            round(contentView, sides[isLeft ? 1 : 0])
            round(bar, sides[isLeft ? 0 : 1])
        }

        private func round(_ view: NSView, _ corners: CACornerMask) {
            view.wantsLayer = true
            view.layer?.cornerRadius = PlainText.radius
            view.layer?.cornerCurve = .continuous
            view.layer?.maskedCorners = corners
            view.layer?.masksToBounds = true
        }
    }

    private final class TextView: NSTextView, DialogField {
        var takesKeyboard = false

        /// In Quick Look it is selected with the mouse, though its window never has the keyboard.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // SwiftUI moves it. Something else may have the keyboard by then, as a button reached with Tab. What is
            // selected stays as it was.
            if takesKeyboard, let window, window.firstResponder === window { window.makeFirstResponder(self) }
        }
    }
}
