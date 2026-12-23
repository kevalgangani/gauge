import AppKit
import SwiftUI

/// A view in a window that never shows, to read what VoiceOver would of it and press its buttons.
@MainActor
public struct HostedView {
    private let window: NSWindow
    private let host: NSView

    /// Hosts `view` at `width`, as tall as it asks to be.
    public init(_ view: some View, width: CGFloat = 320) {
        let host = NSHostingView(rootView: view.frame(width: width))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        self.host = host
    }

    /// Every element, in reading order, once SwiftUI has applied what changed.
    public func elements() async throws -> [AccessibilityElement] {
        _ = AccessibilityElement(of: host)
        try await Task.sleep(for: .milliseconds(80))
        // A control that changed the view can change how tall it is.
        host.setFrameSize(host.fittingSize)
        return AccessibilityElement(of: host).all
    }
}
