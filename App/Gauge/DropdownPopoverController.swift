import AppKit
import GaugeUI
import QuartzCore
import SwiftUI

/// A dropdown popover's content controller: it holds the SwiftUI dropdown and sizes the
/// popover to it, at once as the popover opens, and smoothly while it is shown, so a
/// dropdown that grows or shrinks (a list expanding, rows arriving) resizes in step with its
/// content instead of jumping.
///
/// Left to size itself (`sizingOptions`), the hosting controller makes `NSPopover` resize
/// the content view in one step and never animate growth. So the hosting view sits at the
/// top of this controller's view at a fixed height, clipped by the popover, and
/// `PopoverContent` reports its height: while shown, the popover moves to it one display
/// frame at a time with its own animation off (``DropdownResize``), its bottom edge
/// revealing or covering the content in step with the content's own animation. The arrow
/// stays on the status item. With Reduce Motion on, the size changes at once.
final class DropdownPopoverController: NSViewController {
    let content: NSHostingController<PopoverContent>
    private weak var popover: NSPopover?
    /// Whether the popover is on screen, between `viewDidAppear` and `viewWillDisappear`.
    private var isShowing = false
    /// Whether it holds what the dropdown shows, which is let go of while it is closed.
    private(set) var holdsDetail = true
    /// How long a closed dropdown keeps what it drew, so opening it again soon is instant and
    /// finds everything as it was.
    static let holdAfterClosing: Duration = .seconds(60)
    /// Waits for that time to pass.
    private(set) var release: Task<Void, Never>?
    /// The resize in progress, if any.
    private var resize: DropdownResize?
    private var displayLink: CADisplayLink?
    /// The heights of the connected screens.
    private let screenHeights: @MainActor () -> [CGFloat]

    /// Holds `content` in `popover`, which this controller becomes the content of.
    ///
    /// - Parameter screenHeights: The heights of the connected screens; tests pass their own.
    init(
        content: NSHostingController<PopoverContent>, popover: NSPopover,
        screenHeights: @escaping @MainActor () -> [CGFloat] = { NSScreen.screens.map(\.frame.height) }
    ) {
        self.content = content
        self.popover = popover
        self.screenHeights = screenHeights
        super.init(nibName: nil, bundle: nil)
        content.sizingOptions = []
        addChild(content)
        reportHeights()
        popover.contentViewController = self
        // A taller screen connected later needs a taller hosting view. The center drops this
        // selector-based observer by itself when the controller goes away.
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Replaces the dropdown, which keeps reporting its height here.
    func setRootView(_ rootView: PopoverContent) {
        content.rootView = rootView
        reportHeights()
    }

    /// Replaces the dropdown with one that holds its detail again.
    func setDropdown(_ rootView: PopoverContent) {
        holdsDetail = true
        setRootView(rootView)
    }

    /// The dropdown opens: what it drew stays. `rebuild` puts a dropdown in with ``setDropdown(_:)``
    /// if this one was let go of, or with `rebuilding` in any case.
    func reopen(rebuilding: Bool, _ rebuild: () -> Void) {
        release?.cancel()
        release = nil
        if rebuilding || !holdsDetail { rebuild() }
    }

    /// The dropdown closed. The open row closes, so it opens the same way next time. The history
    /// goes: a popover keeps its views, so a graph left on a recorded range would go on reading the
    /// store. And what it drew is let go of once it has stayed closed for ``holdAfterClosing``, as it
    /// would otherwise stay in memory until it opens again.
    func dropdownDidClose(releasingOn clock: any Clock<Duration>) {
        content.rootView.openRow.close()
        setRootView(content.rootView.with { $0.history = nil })
        release?.cancel()
        release = Task { [weak self] in
            try? await clock.sleep(for: Self.holdAfterClosing)
            guard !Task.isCancelled, let self, self.popover?.isShown != true else { return }
            self.releaseDetail()
        }
    }

    private func releaseDetail() {
        holdsDetail = false
        content.rootView = content.rootView.with { $0.detail = AnyView(EmptyView()) }
    }

    private func reportHeights() {
        content.rootView = content.rootView.with {
            $0.heightChanged = { [weak self] height in self?.contentHeightChanged(height) }
        }
    }

    override func loadView() {
        let container = TopAnchoredView(frame: NSRect(origin: .zero, size: fittingSize()))
        // One height for good: resizing the hosting view, even once per resize, makes
        // SwiftUI move the content while it animates. The popover's edge clips it instead.
        content.view.frame = NSRect(x: 0, y: 0, width: container.bounds.width, height: contentHeight)
        content.view.autoresizingMask = [.width]
        container.addSubview(content.view)
        view = container
    }

    /// The hosting view's height: as tall as the tallest screen, so no dropdown outgrows it.
    private var contentHeight: CGFloat {
        screenHeights().max() ?? 2_000
    }

    /// Follows the tallest screen when displays are connected, removed or rearranged.
    @objc private func screensChanged(_ notification: Notification) {
        guard isViewLoaded else { return }
        content.view.frame.size.height = contentHeight
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        // Open at the content's size: it may have changed while the popover was closed.
        let size = fittingSize()
        preferredContentSize = size
        popover?.contentSize = size
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        isShowing = true
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        isShowing = false
        stopResizing()
    }

    /// The dropdown's own size, the width it asks for and the height its content needs.
    private func fittingSize() -> NSSize {
        content.sizeThatFits(in: NSSize(width: CGFloat.greatestFiniteMagnitude, height: 0))
    }

    private func contentHeightChanged(_ height: CGFloat) {
        guard isShowing, let popover else { return }
        let size = NSSize(width: popover.contentSize.width, height: height)
        guard size != (resize?.target ?? popover.contentSize) else { return }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            stopResizing()
            apply(size, to: popover)
            return
        }
        resize = DropdownResize(from: popover.contentSize, to: size, startTime: CACurrentMediaTime())
        if displayLink == nil {
            let link = view.displayLink(target: self, selector: #selector(step))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let popover, isShowing, let resize else {
            stopResizing()
            return
        }
        let now = CACurrentMediaTime()
        apply(resize.size(at: now), to: popover)
        if resize.isFinished(at: now) { stopResizing() }
    }

    private func stopResizing() {
        displayLink?.invalidate()
        displayLink = nil
        resize = nil
    }

    /// Sets the size without the popover's own animation, which would size the content in
    /// one step.
    private func apply(_ size: NSSize, to popover: NSPopover) {
        let animates = popover.animates
        popover.animates = false
        popover.contentSize = size
        popover.animates = animates
        preferredContentSize = size
    }
}

/// A view whose subviews are placed from its top edge and clipped at its bounds.
private final class TopAnchoredView: NSView {
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// One resize of a dropdown: its size at any moment, on the same curve and over the same
/// time as what opens and closes in the dropdowns (``GaugeUI/DisclosureMotion``).
struct DropdownResize {
    /// How long a resize takes.
    static let duration: CFTimeInterval = DisclosureMotion.duration

    let start: NSSize
    let target: NSSize
    let startTime: CFTimeInterval

    init(from start: NSSize, to target: NSSize, startTime: CFTimeInterval) {
        self.start = start
        self.target = target
        self.startTime = startTime
    }

    /// Whether the resize has reached its target by `time`.
    func isFinished(at time: CFTimeInterval) -> Bool { time - startTime >= Self.duration }

    /// The size at `time`, rounded to whole points.
    func size(at time: CFTimeInterval) -> NSSize {
        let progress = Self.easeInOut(min(max((time - startTime) / Self.duration, 0), 1))
        func interpolate(_ from: CGFloat, _ end: CGFloat) -> CGFloat { (from + (end - from) * progress).rounded() }
        return NSSize(
            width: interpolate(start.width, target.width), height: interpolate(start.height, target.height))
    }

    /// CSS and SwiftUI's ease-in-out, the cubic Bézier through (0.42, 0) and (0.58, 1):
    /// the eased progress at linear `progress` in 0...1.
    static func easeInOut(_ progress: Double) -> Double {
        guard progress > 0 else { return 0 }
        guard progress < 1 else { return 1 }
        // One coordinate of the curve at parameter `param`, given its two control values.
        func bezier(_ param: Double, _ first: Double, _ second: Double) -> Double {
            let rest = 1 - param
            return 3 * rest * rest * param * first + 3 * rest * param * param * second + param * param * param
        }
        // The curve's x grows with its parameter, so bisection finds the parameter at `progress`.
        var low = 0.0
        var high = 1.0
        for _ in 0..<40 {
            let mid = (low + high) / 2
            if bezier(mid, 0.42, 0.58) < progress { low = mid } else { high = mid }
        }
        return bezier((low + high) / 2, 0, 1)
    }
}
