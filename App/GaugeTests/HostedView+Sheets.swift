import AppKit
import GaugeTestSupport
import Testing

extension HostedView {
    /// Presses the control named `label` and returns the sheet that it opens over the page.
    ///
    /// macOS keeps sheets on a screen, wherever their window is. So the page is in the middle of one, where
    /// the sheet has room to grow as it does for the user, and nobody sees them: both are transparent.
    func sheet(openedWith label: String) async throws -> NSWindow {
        let screen = try #require(NSScreen.main).visibleFrame
        window.alphaValue = 0
        window.setFrameOrigin(
            CGPoint(x: screen.midX - window.frame.width / 2, y: screen.midY - window.frame.height / 2))
        window.orderFrontRegardless()
        let control = try #require(try await element(label))
        // It is there before it is shown, but not yet `attachedSheet`.
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.willBeginSheetNotification, object: window, queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                for sheet in NSApp.windows where !before.contains(ObjectIdentifier(sheet)) { sheet.alphaValue = 0 }
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        control.press { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        #expect(sheet.alphaValue == 0)
        return sheet
    }
}
