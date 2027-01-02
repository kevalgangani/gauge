import AppKit
import SwiftUI

/// Shows a notice like the volume one macOS shows: low in the middle of the screen with the pointer, also
/// over an app in full screen, gone after a moment. It never takes focus or clicks, so VoiceOver is told what it says.
@MainActor
public final class NoticePanel {
    private(set) var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    private let level: NSWindow.Level
    private let announce: @MainActor (String) -> Void
    /// What VoiceOver was told of the notice that shows now, if that stays until it is taken away.
    private var lasting: String?

    /// A panel that shows nothing yet. `level` is how high it floats, for a notice that belongs over a higher window,
    /// and `announce` speaks through VoiceOver.
    public init(
        level: NSWindow.Level = .statusBar,
        announce: @escaping @MainActor (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    ) {
        (self.level, self.announce) = (level, announce)
    }

    /// Both lines of a notice as VoiceOver says them.
    public nonisolated static func words(_ title: String, _ detail: String?) -> String {
        guard let detail else { return title }
        return title + (title.last?.isPunctuation == true ? " " : ". ") + detail
    }

    /// Shows `notice` for `duration` seconds, in place of any that shows. With nil it stays until ``hide()`` or the
    /// next one, a little higher than others.
    ///
    /// VoiceOver says `text`, and that of a notice that stays only once. Nil is for what it says anyway, as the new
    /// value of a switch that the user is at.
    public func show(_ notice: some View, for duration: TimeInterval?, saying text: String?) {
        if let text, text != lasting { announce(text) }
        lasting = duration == nil ? text : nil
        let panel = panel ?? Self.makePanel()
        panel.level = level
        self.panel = panel
        let host = NSHostingView(rootView: notice)
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrameOrigin(Self.origin(of: host.fittingSize, on: frame, isLasting: duration == nil))
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        hideWork?.cancel()
        hideWork = nil
        guard let duration else { return }
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    /// Where a notice goes that is `size` large. One that stays until it is taken away goes above the usual place, so
    /// the notices of other tools can be seen that come and go meanwhile.
    static func origin(of size: CGSize, on screen: CGRect, isLasting: Bool) -> CGPoint {
        let usual = screen.minY + screen.height * 0.14
        return CGPoint(x: screen.midX - size.width / 2, y: isLasting ? usual + size.height + 12 : usual)
    }

    /// Takes away the notice that shows, if any, before its time.
    public func hide() {
        hideWork?.cancel()
        lasting = nil
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.25
            panel?.animator().alphaValue = 0
        }
    }

    /// An empty panel that floats above everything and lets clicks through.
    public static func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        return panel
    }
}

/// What a ``NoticePanel`` shows: a capsule with a symbol in a circle and one or two lines.
public struct NoticeCapsule: View {
    private let symbolName: String
    private let title: Text
    private let detail: Text?
    private let accent: Color?
    private let maximumTextWidth: CGFloat?

    /// Creates a notice. `accent` fills the circle, for something that stays on. Text wider than
    /// `maximumTextWidth` is cut.
    public init(
        symbolName: String, title: Text, detail: Text?, accent: Color?, maximumTextWidth: CGFloat? = nil
    ) {
        self.symbolName = symbolName
        self.title = title
        self.detail = detail
        self.accent = accent
        self.maximumTextWidth = maximumTextWidth
    }

    /// The capsule.
    public var body: some View {
        HStack(spacing: 12) {
            symbol
            texts
        }
        .padding(.leading, 13)
        .padding(.trailing, 22)
        .frame(minWidth: 240, minHeight: 64, alignment: .leading)
        // Round ends: the border of a continuous capsule has a stray line beyond each of them.
        .background(.regularMaterial, in: .capsule(style: .circular))
        .overlay { Capsule(style: .circular).strokeBorder(.separator) }
    }

    @ViewBuilder private var texts: some View {
        let lines = VStack(alignment: .leading, spacing: 1) {
            title.font(.system(size: 13, weight: .semibold))
            detail?.font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        if let maximumTextWidth {
            ViewThatFits(in: .horizontal) {
                lines.fixedSize()
                lines
            }
            .frame(maxWidth: maximumTextWidth, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            lines.fixedSize()
        }
    }

    private var symbol: some View {
        Image(systemName: symbolName)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(accent == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            // Odd, as the symbol's own height is.
            .frame(width: 39, height: 39)
            .background(accent.map(AnyShapeStyle.init) ?? AnyShapeStyle(.quaternary), in: .circle)
            .accessibilityHidden(true)
    }
}
