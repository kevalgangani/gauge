import AppKit
import GaugeCore

// MARK: - Items without a place in the menu bar yet

extension StatusBarController {
    /// Whether macOS has given `statusItem` its place. That takes half a second after launch, longer on
    /// a busy Mac, and a popover shown at an item before that doesn't appear.
    static func hasPlace(_ statusItem: NSStatusItem) -> Bool {
        (statusItem.button?.window?.frame.height ?? 0) > 0
    }

    /// Calls `open` as soon as the status item has its place, for a dropdown asked for before that: by a
    /// clicked alert, which can start Gauge, or by a shortcut. Forgotten when another dropdown is asked
    /// for first, or when `item` finds the status item gone.
    func openOncePlaced(_ item: @escaping @MainActor () -> NSStatusItem?, open: @escaping @MainActor () -> Void) {
        forgetWaitingDropdown()
        // An item gets its place by its window getting a size.
        waitingDropdown = NotificationObservation(NSWindow.didResizeNotification, center: .default) { [weak self] in
            guard let self, self.waitingDropdown != nil else { return }
            guard let item = item() else { return self.forgetWaitingDropdown() }
            guard Self.hasPlace(item) else { return }
            self.forgetWaitingDropdown()
            // Once AppKit is done with resizing that window.
            RunLoop.main.perform { MainActor.assumeIsolated { open() } }
        }
    }

    /// Drops the dropdown that waits for its item, if any.
    func forgetWaitingDropdown() {
        waitingDropdown?.cancel()
        waitingDropdown = nil
    }
}
