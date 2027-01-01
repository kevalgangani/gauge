import AppKit
import GaugeTestSupport
import Testing

extension NSWindow {
    /// Presses `control` in this window and gives the dialog it opens. macOS moves a window onto the screen for that,
    /// so both are made transparent first, and nobody sees either.
    @MainActor func hiddenSheet(openedBy control: AccessibilityElement) throws -> NSWindow {
        alphaValue = 0
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        let hiding = NotificationCenter.default.addObserver(
            forName: NSWindow.willBeginSheetNotification, object: self, queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                for sheet in NSApp.windows where !before.contains(ObjectIdentifier(sheet)) { sheet.alphaValue = 0 }
            }
        }
        defer { NotificationCenter.default.removeObserver(hiding) }
        control.press { attachedSheet != nil }
        let sheet = try #require(attachedSheet)
        #expect(sheet.alphaValue == 0)
        return sheet
    }
}
