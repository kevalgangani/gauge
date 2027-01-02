import AppKit
import SwiftUI

/// The window of ``QuickLook``, over the panel and never in front of its cards.
///
/// It belongs to the panel, which keeps the keyboard: this window never gets it, so Gauge is never active because of it
/// and the focus is where it was once it closes. macOS's own Quick Look panel would take the keyboard, and with it
/// close the panel.
@MainActor
final class QuickLookWindow {
    /// Takes clicks at once. In a window that never has the keyboard, the first one would do nothing.
    private final class Host: NSHostingView<QuickLookBox> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    let panel = QuickLookPanel()
    private let look: QuickLook
    /// Where the queue lies while it is open, as long as it can get.
    var queuePlace: () -> CGRect? = { nil }
    /// The part of the screen that it may use.
    private var visible = CGRect.zero
    /// Another number each time it opens or closes.
    private var turn = 0

    init(_ look: QuickLook) { self.look = look }

    /// Shows it over `parent`, which lies at the bottom of `visible`. `add` makes it a window of `parent`.
    func show(
        over parent: ClipPanel, in visible: CGRect, isStill: Bool, add: (ClipPanel, NSWindow) -> Void
    ) {
        guard panel.parent == nil else { return }
        turn += 1
        self.visible = visible
        // Before anyone can see it.
        panel.sharingType = parent.sharingType
        let host = Host(rootView: QuickLookBox(look: look))
        // What it shows decides the size, and not the views.
        host.sizingOptions = []
        panel.contentView = host
        // It still has the frame of the last time, which can be on another screen.
        place()
        follow(turn)
        panel.alphaValue = isStill ? 1 : 0
        add(parent, panel)
        guard !isStill else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 1
        }
    }

    /// Nothing of what it showed is left when this returns.
    func close() {
        turn += 1
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        panel.contentView = nil
    }

    /// Goes along when the screen changes.
    func move(in visible: CGRect) {
        self.visible = visible
        place()
    }

    /// Makes room for the queue, or takes it back.
    func queueMoved() { if panel.parent != nil { place() } }

    /// Gives it the size for what is shown, now and with each change.
    private func follow(_ turn: Int) {
        guard turn == self.turn else { return }
        let content = withObservationTracking {
            look.content
        } onChange: { [weak self] in
            // It has its new value only after this.
            Task { @MainActor in self?.follow(turn) }
        }
        // Until the next one is read it stays as large as it is.
        if content != .loading, content != .searching { place() }
    }

    /// Lays out the whole text at once. AppKit guesses how high it is before that, and then a scroll bar that is always
    /// shown comes for one that fits, and stays. Not for a long one, which would take too long.
    private func layOutText() {
        guard let view = panel.contentView.flatMap(Self.text), let container = view.textContainer else { return }
        view.layoutManager?.ensureLayout(for: container)
    }

    private static func text(in view: NSView) -> NSTextView? {
        view as? NSTextView ?? view.subviews.lazy.compactMap(text).first
    }

    private func place() {
        let queue = queuePlace()
        // It stays on its side of the queue while that is held in the middle.
        let now = panel.parent == nil ? nil : panel.frame
        let most = PanelPlacement.mostForQuickLook(in: visible, beside: queue, now: now)
        let size = QuickLookSize.size(for: look.content, within: most)
        panel.setFrame(PanelPlacement.quickLook(size, in: visible, beside: queue, now: now), display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        if case .text(let text, _) = look.content, QuickLookSize.isMeasured(text) { layOutText() }
        panel.displayIfNeeded()
        // It follows the shape of what is drawn, which macOS only looks at when told to.
        panel.invalidateShadow()
    }
}

/// A window that can be clicked, but never gets the keyboard.
final class QuickLookPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isExcludedFromWindowsMenu = true
        allowsToolTipsWhenApplicationIsInactive = true
        worksWhenModal = true
        // Nobody sees it. VoiceOver says it.
        title = String(localized: "Quick Look", bundle: .module)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// The text in which something is selected, with the mouse.
    var textWithSelection: NSText? {
        guard let text = firstResponder as? NSText, text.selectedRange.length > 0 else { return nil }
        return text
    }
}

/// How large Quick Look is for what it shows.
enum QuickLookSize {
    /// The bar above, with its line.
    static let bar: CGFloat = 41
    private static let least = CGSize(width: 360, height: 240)
    private static let small = CGSize(width: 480, height: 320)
    /// How much of a text is measured. More fills any screen.
    private static let measured = 10_000

    /// Whether all of `text` is measured.
    static func isMeasured(_ text: String) -> Bool { text.utf8.count <= measured }

    /// The size for `content`, as large as it needs and no larger than `most`.
    /// `bars` is what the scroll bar of a text is like.
    @MainActor static func size(
        for content: QuickLook.Content, within most: CGSize, bars: NSScroller.Style = NSScroller.preferredScrollerStyle
    ) -> CGSize {
        let wanted: CGSize =
            switch content {
            case .loading, .searching, .hidden, .gone, .silent, .failed, .color: small
            case .text(let text, _): size(of: text, bars)
            case .picture(let picture): size(ofPicture: picture.width, picture.height, within: most)
            case .files(let files):
                // As the system's own.
                files.contains(where: \.isPreviewed) ? CGSize(width: 800, height: 600) : small
            }
        return CGSize(
            width: min(max(wanted.width, least.width), most.width),
            height: min(max(wanted.height, least.height), most.height))
    }

    @MainActor private static func size(of text: String, _ bars: NSScroller.Style) -> CGSize {
        let (width, inset) = (CGFloat(680), PlainText.readingInset)
        let font = PlainText.font(isCode: CardText.looksLikeCode(text))
        // Around the lines is some room of the text view's own.
        let room = CGSize(width: width - 2 * inset.width - 10, height: .greatestFiniteMagnitude)
        let lines = (String(text.prefix(measured)) as NSString).boundingRect(
            with: room, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        // A bar that isn't drawn over the text can come for a moment while that is laid out. Without room of its own it
        // would make the text narrower and so too tall, and would stay.
        let side = bars == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        return CGSize(width: width + side, height: (lines.height + 2 * inset.height + bar + 4).rounded(.up))
    }

    /// As large as the picture is, or smaller with the same shape.
    private static func size(ofPicture width: Int, _ height: Int, within most: CGSize) -> CGSize {
        let room = CGSize(width: most.width - 2 * margin, height: most.height - bar - 2 * margin)
        let (width, height) = (CGFloat(max(width, 1)), CGFloat(max(height, 1)))
        let scale = max(0, min(1, room.width / width, room.height / height))
        return CGSize(
            width: (width * scale).rounded() + 2 * margin, height: (height * scale).rounded() + bar + 2 * margin)
    }

    /// Around a picture.
    static let margin: CGFloat = 10
}
