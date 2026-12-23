import AppKit
import SwiftUI

/// How long the pointer rests or is away before a hover popover opens or closes.
public enum HoverPopoverTiming {
    /// The rest on the anchor before the popover opens.
    public static let showDelay: Duration = .milliseconds(300)
    /// The time away from both the anchor and the popover before it closes.
    public static let graceDelay: Duration = .milliseconds(250)
}

/// A popover shown beside the dropdown after the pointer rests on an anchor inside it, like a
/// submenu (``HoverPopoverState``): it opens after ``HoverPopoverTiming/showDelay`` and closes
/// when the pointer has left both the anchor and the popover for
/// ``HoverPopoverTiming/graceDelay``, on Esc (the first Esc only), on a click anywhere outside
/// it, when another hover popover opens (``HoverPopoverRegistry``), when the dropdown closes,
/// or when told to.
///
/// It is a popover of its own, so it has exactly the dropdown's background. It closes only
/// when told to, so the dropdown stays open, and the dropdown gets the keyboard back when it
/// closes. Its content takes the first click and is dropped when it closes.
@MainActor
public final class HoverPopoverController<Content: View>: HoverPopoverDismissing {
    /// Called when the popover appears or disappears.
    public var onVisibilityChange: ((Bool) -> Void)?

    private var state = HoverPopoverState()
    private var popover: NumberedPopover?
    private let popoverDelegate = HoverPopoverDelegate()
    private weak var anchor: NSView?
    private weak var dropdownWindow: NSWindow?
    private var pending: Task<Void, Never>?
    private var keyMonitor: Any?
    private var clickMonitors: [Any] = []
    private var dropdownObserver: (any NSObjectProtocol)?
    private let side: HoverPopoverSide
    private let makeContent: @MainActor (_ visibleFrame: CGRect) -> Content?

    /// Whether the popover is shown.
    public var isVisible: Bool { state.isVisible }

    /// A controller whose popover opens on `side` of the dropdown when it fits there.
    ///
    /// - Parameter content: The popover's content for a screen with `visibleFrame`, made each
    ///   time it opens and sized to fit; nil shows nothing.
    public init(prefers side: HoverPopoverSide, content: @escaping @MainActor (_ visibleFrame: CGRect) -> Content?) {
        self.side = side
        self.makeContent = content
        // Only the shown popover's close counts: one closed earlier that finishes closing
        // later must not cancel a reopen already scheduled.
        popoverDelegate.onClose = { [weak self] number in
            guard let self, self.state.isCurrent(number) else { return }
            self.dismiss()
        }
    }

    /// Released while shown (its view went away without disappearing first): stop watching
    /// keys and the dropdown, which AppKit would otherwise keep registered for good, and
    /// close the popover.
    isolated deinit {
        pending?.cancel()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        clickMonitors.forEach(NSEvent.removeMonitor)
        if let dropdownObserver { NotificationCenter.default.removeObserver(dropdownObserver) }
        popover?.close()
    }

    /// The pointer entered or left the anchor, whose tracking view is `anchor`.
    public func anchorHovered(_ hovering: Bool, anchor: NSView) {
        self.anchor = anchor
        apply(state.anchorHovered(hovering))
    }

    /// Handles a key press in the app; returns whether the popover used it (Esc while shown).
    public func handleKeyDown(keyCode: UInt16) -> Bool {
        guard HoverPopoverState.isEscape(keyCode), state.escapePressed() else { return false }
        dismiss()
        return true
    }

    /// Closes the popover at once and gives the keyboard back to the dropdown.
    public func dismiss() {
        pending?.cancel()
        pending = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        clickMonitors.forEach(NSEvent.removeMonitor)
        clickMonitors = []
        if let dropdownObserver { NotificationCenter.default.removeObserver(dropdownObserver) }
        dropdownObserver = nil
        guard let popover else { return }
        self.popover = nil
        HoverPopoverRegistry.didDismiss(self)
        state.didDismiss()
        popover.close()
        if let dropdownWindow, dropdownWindow.isVisible { dropdownWindow.makeKey() }
        onVisibilityChange?(false)
    }

    private func popoverHovered(_ hovering: Bool) {
        apply(state.popoverHovered(hovering))
    }

    private func apply(_ command: HoverPopoverState.Command) {
        switch command {
        case .none:
            break
        case .cancelPending:
            pending?.cancel()
            pending = nil
        case .scheduleShow:
            schedule(after: HoverPopoverTiming.showDelay) { if $0.state.showDelayPassed() { $0.show() } }
        case .scheduleHide:
            schedule(after: HoverPopoverTiming.graceDelay) { if $0.state.graceDelayPassed() { $0.dismiss() } }
        }
    }

    private func schedule(after delay: Duration, _ work: @escaping @MainActor (HoverPopoverController) -> Void) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            work(self)
        }
    }

    private func show() {
        guard let anchor, let window = anchor.window, let content = window.contentView, let screen = window.screen,
            let view = makeContent(screen.visibleFrame)
        else { return }
        let host = FirstMouseHostingView(
            rootView: HoverPopoverRoot(content: view) { [weak self] hovering in self?.popoverHovered(hovering) })
        let size = host.fittingSize
        host.frame.size = size
        let controller = NSViewController()
        controller.view = host
        // Hug the content: no space beyond it.
        controller.preferredContentSize = size
        HoverPopoverRegistry.willShow(self)
        // Making the content, and closing another popover, can have changed the dropdown. AppKit
        // raises an exception for a view without a window.
        guard content.window === window else { return HoverPopoverRegistry.didDismiss(self) }
        let popover = NumberedPopover(number: state.didShow())
        popover.contentViewController = controller
        popover.contentSize = size
        popover.behavior = .applicationDefined
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.delegate = popoverDelegate
        let anchorRect = anchor.convert(anchor.bounds, to: content)
        let edge = HoverPopoverPlacement.edge(
            width: size.width, dropdown: HoverPopoverPlacement.screenRect(of: content), screen: screen.visibleFrame,
            prefers: side)
        self.popover = popover
        dropdownWindow = window
        popover.show(
            relativeTo: HoverPopoverPlacement.positioningRect(anchor: anchorRect, content: content.bounds),
            of: content, preferredEdge: edge)
        window.makeKey()
        watch(dropdown: window)
        onVisibilityChange?(true)
    }

    /// Esc goes to the popover first; a click outside the popover, in Gauge or another app,
    /// closes it, as with a menu; the popover closes with the dropdown.
    private func watch(dropdown window: NSWindow) {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let local = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            let clickWindow = event.window
            MainActor.assumeIsolated {
                guard let self, let popoverWindow = self.popover?.contentViewController?.view.window,
                    clickWindow !== popoverWindow
                else { return }
                self.dismiss()
            }
            return event
        }
        let global = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
        clickMonitors = [local, global].compactMap(\.self)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let used = MainActor.assumeIsolated { self?.handleKeyDown(keyCode: keyCode) == true }
            return used ? nil : event
        }
        dropdownObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.dropdownWindow?.isVisible != true { self?.dismiss() }
            }
        }
    }
}

/// A popover that knows which of its controller's popovers it is.
private final class NumberedPopover: NSPopover {
    let number: Int

    init(number: Int) {
        self.number = number
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

/// Drops a closed popover's content, so anything it runs (such as a refresh) stops, and tells
/// the controller which popover closed.
private final class HoverPopoverDelegate: NSObject, NSPopoverDelegate {
    var onClose: (@MainActor (Int) -> Void)?

    func popoverDidClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            guard let popover = notification.object as? NumberedPopover else { return }
            popover.contentViewController = nil
            onClose?(popover.number)
        }
    }
}

/// The popover's content, reporting when the pointer is on it.
private struct HoverPopoverRoot<Content: View>: View {
    let content: Content
    let onHover: @MainActor (Bool) -> Void

    var body: some View {
        content.background { HoverTracker { hovering, _ in onHover(hovering) } }
    }
}

/// A hosting view that takes the first click, so the popover works while the dropdown, not
/// the popover, is key.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
