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
    convenience init(form rows: some View) {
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

    /// Every element of the view, in reading order, once SwiftUI has applied what changed.
    public func elements() async throws -> [AccessibilityElement] {
        // SwiftUI builds them only once something asks.
        _ = root
        try await Task.sleep(for: .milliseconds(80))
        return Array(root.all.dropFirst())
    }

    /// The first element whose label starts with `label`.
    public func element(_ label: String) async throws -> AccessibilityElement? {
        try await elements().first { $0.label.hasPrefix(label) }
    }

    /// Gives the view the height it asks for now, as the popover does.
    public func resizeToFit() async throws {
        for _ in 0..<2 {
            try await Task.sleep(for: .milliseconds(50))
            window.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
        }
        try await Task.sleep(for: .milliseconds(350))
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
