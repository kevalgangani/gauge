import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Draws the Links page and its question, to look at beside the mockup. Does nothing unless GAUGE_RENDER_DIR names a
/// folder for the pictures.
@MainActor
@Suite(.enabled(if: ViewRenderer.writes), .survivesRunLoopStops, .serialized) struct LinksTabPictureTests {
    private let settings = ClipboardSettings(defaults: TestDefaults().defaults)

    /// The page in a window as wide as in Settings, on no screen.
    private func window(isDark: Bool) -> NSWindow {
        settings.isEnabled = true
        let size = CGSize(width: 686, height: 300)
        let host = NSHostingView(rootView: Form { LinksTab(settings: settings) }.formStyle(.grouped))
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -6_000, y: 200), size: size), styleMask: [.borderless],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        window.contentView = host
        window.setContentSize(size)
        return window
    }

    @Test func page() async throws {
        for isOn in [true, false] {
            settings.linkPreviews = isOn
            for isDark in [false, true] {
                let window = window(isDark: isDark)
                defer { window.close() }
                try await WindowRenderer.write(
                    window, named: isOn ? "settings-links-on" : "settings-links", isDark: isDark)
            }
        }
    }

    @Test func question() async throws {
        settings.linkPreviews = false
        for isDark in [false, true] {
            let window = window(isDark: isDark)
            defer { window.close() }
            // The first picture makes the window look active.
            try await WindowRenderer.write(window, named: "settings-links", isDark: isDark)
            let content = try #require(window.contentView)
            let question = try window.hiddenSheet(
                openedBy: try #require(AccessibilityElement(of: content).first(.checkBox)))
            try await Task.sleep(for: .seconds(1))
            // macOS moved it onto the screen. A transparent window has no picture, so it has to leave that first.
            window.setFrameOrigin(CGPoint(x: -6_000, y: 200))
            try #require(!NSScreen.screens.contains { $0.frame.intersects(window.frame) })
            window.alphaValue = 1
            try await Task.sleep(for: .milliseconds(300))
            let page = try #require(WindowRenderer.image(of: window))
            // There is no picture of a dialog's window, so that draws itself, without the glass it lies on.
            let dialog = try #require(question.contentView.flatMap { ViewRenderer.image(of: $0) })
            try ViewRenderer.save(dialog.laid(on: page, isDark: isDark), named: "links-consent", isDark: isDark)
            window.endSheet(question)
        }
    }
}
