import AppKit
import GaugeTestSupport
import Testing

extension NSWindow {
    /// Presses `control` in this window and gives the dialog it opens. macOS moves a window onto the screen for that,
    /// so both are made transparent first, and nobody sees either.
    @MainActor func hiddenSheet(openedBy control: AccessibilityElement) throws -> NSWindow {
        let hiding = hideSheets()
        defer { NotificationCenter.default.removeObserver(hiding) }
        control.press { attachedSheet != nil }
        let sheet = try #require(attachedSheet)
        #expect(sheet.alphaValue == 0)
        return sheet
    }

    /// The same for one that opens only after something was looked up, which can't be done while the press runs a loop
    /// of its own.
    @MainActor func laterSheet(openedBy control: AccessibilityElement) async throws -> NSWindow {
        let hiding = hideSheets()
        defer { NotificationCenter.default.removeObserver(hiding) }
        control.press()
        #expect(await waitUntil { attachedSheet != nil })
        let sheet = try #require(attachedSheet)
        #expect(sheet.alphaValue == 0)
        return sheet
    }

    @MainActor private func hideSheets() -> any NSObjectProtocol {
        alphaValue = 0
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        return NotificationCenter.default.addObserver(
            forName: NSWindow.willBeginSheetNotification, object: self, queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                for sheet in NSApp.windows where !before.contains(ObjectIdentifier(sheet)) { sheet.alphaValue = 0 }
            }
        }
    }
}
