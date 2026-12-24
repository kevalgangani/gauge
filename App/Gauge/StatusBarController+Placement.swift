import AppKit
import GaugeCore

// MARK: - Dropdowns that have to wait

extension StatusBarController {
    /// Whether macOS has given `statusItem` its place. That takes half a second after launch, longer on
    /// a busy Mac, and a popover shown at an item before that doesn't appear.
    static func hasPlace(_ statusItem: NSStatusItem) -> Bool {
        (statusItem.button?.window?.frame.height ?? 0) > 0
    }

    /// Calls `open` as soon as the status item has its place, for a dropdown asked for before that: by a
    /// clicked alert, which can start Gauge, or by a shortcut. Forgotten when another dropdown is asked
    /// for first, when `item` finds the status item gone, or after ``placePatience``: nobody expects a
    /// dropdown any more that opens by itself then.
    func openOncePlaced(_ item: @escaping @MainActor () -> NSStatusItem?, open: @escaping @MainActor () -> Void) {
        forgetWaitingDropdown()
        let deadline = ContinuousClock.now + placePatience
        // An item gets its place by its window getting a size.
        waitingDropdown = NotificationObservation(NSWindow.didResizeNotification, center: .default) { [weak self] in
            guard let self, self.waitingDropdown != nil else { return }
            guard let item = item(), .now < deadline else { return self.forgetWaitingDropdown() }
            guard Self.hasPlace(item) else { return }
            self.forgetWaitingDropdown()
            // Once AppKit is done with resizing that window.
            RunLoop.main.perform { MainActor.assumeIsolated { open() } }
        }
    }

    /// Calls `open` once `popover` has closed, for a dropdown asked for while it still does: clicking an
    /// alert closes the dropdown first. Forgotten when another one is asked for first.
    func openOnceClosed(_ popover: DropdownPopover, open: @escaping @MainActor () -> Void) {
        forgetWaitingDropdown()
        waitingDropdown = NotificationObservation(NSPopover.didCloseNotification, center: .default) { [weak self] in
            guard let self, self.waitingDropdown != nil, !popover.isShown else { return }
            self.forgetWaitingDropdown()
            // Once everybody has heard of the close.
            RunLoop.main.perform { MainActor.assumeIsolated { open() } }
        }
    }

    /// Drops the dropdown that waits, if any.
    func forgetWaitingDropdown() {
        waitingDropdown?.cancel()
        waitingDropdown = nil
    }
}
