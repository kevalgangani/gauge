import AppKit
import SwiftUI

/// A view in a window that never shows, to read what VoiceOver would of it and press its buttons.
@MainActor
public final class HostedView {
    /// The window. It lives as long as this does.
    public let window: NSWindow
    private let host: NSView

    /// Hosts `view` at `width`, as tall as it asks to be.
    public convenience init(_ view: some View, width: CGFloat = 320, isDark: Bool = false) {
        let host = NSHostingView(rootView: view.frame(width: width))
        self.init(host, size: host.fittingSize, styleMask: .borderless)
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }

    /// Hosts `rows` in a grouped form, as Settings shows them, in a window that takes clicks and keys.
    public convenience init(form rows: some View) {
        self.init(
            NSHostingView(rootView: Form { rows }.formStyle(.grouped)), size: CGSize(width: 600, height: 400),
            styleMask: .titled, windowType: ActiveApp.Window.self)
    }

    private init(
        _ host: NSView, size: CGSize, styleMask: NSWindow.StyleMask, windowType: NSWindow.Type = NSWindow.self
    ) {
        self.host = host
        host.frame = CGRect(origin: .zero, size: size)
        window = windowType.init(contentRect: host.frame, styleMask: styleMask, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
    }

    /// The view and all it offers to VoiceOver, as it is now.
    var root: AccessibilityElement { AccessibilityElement(of: host) }

    /// Every element of the view, in reading order, once SwiftUI has applied what changed. It does so on
    /// the next turns of the run loop, however long they take, so this looks until it finds the same
    /// twice in a row.
    public func elements() async throws -> [AccessibilityElement] {
        var last: [String] = []
        return try await elements { found in
            let now = found.map { "\($0.role) \($0.spoken) \($0.frame)" }
            defer { last = now }
            return !now.isEmpty && now == last
        }
    }

    /// The elements as soon as `condition` holds for them, for what comes later than the next turns, such
    /// as something read in the background. After ten seconds, whatever there is.
    public func elements(
        until condition: ([AccessibilityElement]) -> Bool
    ) async throws -> [AccessibilityElement] {
        let deadline = ContinuousClock.now + .seconds(10)
        while true {
            // SwiftUI builds them only once something asks.
            let found = Array(root.all.dropFirst())
            if condition(found) || ContinuousClock.now > deadline { return found }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// The first element whose label starts with `label`.
    public func element(_ label: String) async throws -> AccessibilityElement? {
        try await elements().first { $0.label.hasPrefix(label) }
    }

    /// Gives the view the height it asks for, as the popover does, until it asks for no other.
    public func resizeToFit() async throws {
        var height: CGFloat = -1
        let deadline = ContinuousClock.now + .seconds(10)
        while height != host.fittingSize.height, ContinuousClock.now < deadline {
            height = host.fittingSize.height
            window.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// A picture of the view as it is once pending updates are done.
    public func picture() async throws -> NSBitmapImageRep? {
        _ = try await elements()
        return ViewRenderer.image(of: host)
    }

    /// The scroll view in use; nil when everything fits.
    public var scrollView: NSScrollView? {
        func find(_ view: NSView) -> NSScrollView? {
            view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first
        }
        return find(host)
    }
}

/// Runs `action` inside a run loop of its own, then lets it finish. AppKit's switches and
/// segmented controls stop the run loop they are pressed in, which would be the one the whole test
/// run waits in: it then ends at once, reporting success.
@MainActor public func inOwnRunLoop(_ action: @escaping @MainActor () -> Void) {
    RunLoop.main.perform { MainActor.assumeIsolated(action) }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
}
