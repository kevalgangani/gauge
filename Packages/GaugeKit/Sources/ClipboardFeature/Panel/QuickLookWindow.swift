import AppKit
import GaugeCore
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
    /// What the scroll bar of a text is like.
    var bars: () -> NSScroller.Style = { NSScroller.preferredScrollerStyle }
    /// The part of the screen that it may use.
    private var visible = CGRect.zero
    /// Another number each time it opens or closes.
    private var turn = 0
    /// Finds how high the lines of a text are.
    private let measure: (String) -> CGFloat
    /// The text that was measured last. It is the same one each time the queue or the screen changes.
    private var measured: (text: String, height: CGFloat)?
    /// How large it is for what was read last; nil until something was.
    private var size: CGSize?
    private var barChanges: NotificationObservation?

    init(_ look: QuickLook, measure: @escaping (String) -> CGFloat = { QuickLookSize.height(of: $0) }) {
        (self.look, self.measure) = (look, measure)
        barChanges = NotificationObservation(
            NSScroller.preferredScrollerStyleDidChangeNotification, center: .default
        ) { [weak self] in self?.placeAnew() }
    }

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
        (measured, size) = (nil, nil)
    }

    /// Goes along when the screen changes.
    func move(in visible: CGRect) {
        self.visible = visible
        place()
    }

    /// Makes room for the queue or for scroll bars, or takes it back.
    func placeAnew() { if panel.parent != nil { place() } }

    /// Gives it the size for what is shown, now and with each change.
    private func follow(_ turn: Int) {
        guard turn == self.turn else { return }
        let content = withObservationTracking {
            look.content
        } onChange: { [weak self] in
            // It has its new value only after this.
            Task { @MainActor in self?.follow(turn) }
        }
        if content.isRead { place() }
    }

    /// Lays out the whole text at once. AppKit guesses how high it is before that, and then a scroll bar that is always
    /// shown comes for one that fits, and stays. One that doesn't fit has it anyway, and a long one takes too long.
    private func layOutText() {
        guard let view = panel.contentView.flatMap(Self.text), let container = view.textContainer else { return }
        view.layoutManager?.ensureLayout(for: container)
    }

    static func text(in view: NSView) -> NSTextView? {
        view as? NSTextView ?? view.subviews.lazy.compactMap(text).first
    }

    /// How high the lines of `text` are.
    private func height(of text: String) -> CGFloat {
        if let measured, measured.text == text { return measured.height }
        let height = measure(text)
        measured = (text, height)
        return height
    }

    /// Gives it its size and place. Until the next one is read it stays as large as it is, or as there is room for.
    private func place() {
        let queue = queuePlace()
        // It stays on its side of the queue while that is held in the middle.
        let now = panel.parent == nil ? nil : panel.frame
        let most = PanelPlacement.mostForQuickLook(in: visible, beside: queue, now: now)
        if look.content.isRead {
            size = QuickLookSize.size(for: look.content, within: most, bars: bars(), height: height)
        }
        let wanted = size ?? QuickLookSize.size(for: look.content, within: most)
        let size = CGSize(width: min(wanted.width, most.width), height: min(wanted.height, most.height))
        panel.setFrame(PanelPlacement.quickLook(size, in: visible, beside: queue, now: now), display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        if case .text(let text, _) = look.content, QuickLookSize.isMeasured(text), wanted.height < most.height {
            layOutText()
        }
        panel.displayIfNeeded()
        // It follows the shape of what is drawn, which macOS only looks at when told to.
        panel.invalidateShadow()
    }
}

extension QuickLook.Content {
    /// Whether it is what there is to see of the item, and nothing else is about to come.
    fileprivate var isRead: Bool { self != .loading && self != .searching }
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
    /// How much of a text is measured and laid out at once, as UTF-16 counts it: a character can have many parts. That
    /// fills most screens. All that is done for a text then took about 0.1 to 0.3 s in the scripts that were measured,
    /// the most in Burmese, Khmer and Urdu without spaces.
    private static let measured = 10_000

    /// Whether all of `text` is measured.
    static func isMeasured(_ text: String) -> Bool { text.utf16.count <= measured }

    /// The size for `content`, as large as it needs and no larger than `most`.
    /// `bars` is what the scroll bar of a text is like, and `height` tells how high its lines are.
    @MainActor static func size(
        for content: QuickLook.Content, within most: CGSize,
        bars: NSScroller.Style = NSScroller.preferredScrollerStyle, height: (String) -> CGFloat = { height(of: $0) }
    ) -> CGSize {
        let wanted: CGSize =
            switch content {
            case .loading, .searching, .hidden, .gone, .silent, .failed, .color: small
            case .text(let text, _): size(ofLines: height(text), bars)
            case .picture(let picture): size(ofPicture: picture.width, picture.height, within: most)
            case .files(let files):
                // As the system's own.
                files.contains(where: \.isPreviewed) ? CGSize(width: 800, height: 600) : small
            }
        return CGSize(
            width: min(max(wanted.width, least.width), most.width),
            height: min(max(wanted.height, least.height), most.height))
    }

    /// How wide a text is, without a scroll bar beside it.
    private static let width: CGFloat = 680

    /// How high the lines of `text` are, laid out as ``PlainText`` does. AppKit's own way to measure a text takes eight
    /// times as long for twice as many flags in a line, and finds too little for the high letters of some scripts.
    @MainActor static func height(of text: String) -> CGFloat {
        let font = PlainText.font(isCode: CardText.looksLikeCode(text))
        var start = text
        if !isMeasured(text) {
            let end = text.utf16.index(text.startIndex, offsetBy: measured)
            // Not within a character.
            start = String(text[..<text.rangeOfComposedCharacterSequence(at: end).lowerBound])
        }
        let storage = NSTextStorage(string: start, attributes: [.font: font])
        let layout = NSLayoutManager()
        let lines = NSTextContainer(
            size: CGSize(width: width - 2 * PlainText.readingInset.width, height: .greatestFiniteMagnitude))
        layout.addTextContainer(lines)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: lines)
        return layout.usedRect(for: lines).height
    }

    @MainActor private static func size(ofLines height: CGFloat, _ bars: NSScroller.Style) -> CGSize {
        // A bar that isn't drawn over the text can come for a moment while that is laid out. Without room of its own it
        // would make the text narrower and so too tall, and would stay.
        let side = bars == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        return CGSize(
            width: width + side, height: (height + 2 * PlainText.readingInset.height + bar + 4).rounded(.up))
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
