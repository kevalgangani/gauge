import AppKit
import GaugeUI

// MARK: - Dropdowns opening and closing

extension StatusBarController: NSPopoverDelegate {
    func popoverDidShow(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover, openDetails[ObjectIdentifier(popover)] == nil,
            let id = entries.first(where: { $0.value.popover === popover })?.key,
            let feature = moduleShown(inDropdownOf: id)
        else { return }
        tellDetail(of: popover, shows: feature)
    }

    func popoverDidClose(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover else { return }
        dropdownDidClose(in: popover)
        if let (id, entry) = entries.first(where: { $0.value.popover === popover }) {
            entry.popoverContent.content.rootView.openRow.close()
            restoreOwnModule(id)
            stopReadingHistory(in: entry.popoverContent)
            entry.popoverContent.releaseDetailLater(on: clock)
        }
        dropdownDidClose()
    }

    /// After any dropdown closed: rebuilds the menu bar if it waited for that, and gives focus
    /// back unless another Gauge dropdown opened.
    func dropdownDidClose() {
        if isRebuildPending { reload() }
        // Wait a turn: a click on another Gauge item closes this dropdown first and opens
        // its own right after, and focus should stay with Gauge then.
        Task { @MainActor [weak self] in
            guard let self, !self.isAnyDropdownOpen else { return }
            self.activator.returnFocus()
        }
    }

    /// Opens or closes the dropdown of the instance with `itemID`, as a click on it does.
    func toggleDropdown(itemID: String) {
        // AppKit raises an exception for a popover at a view without a window.
        guard let button = entries[itemID]?.statusItem.button, button.window != nil else { return }
        togglePopover(button)
    }

    func togglePopover(_ sender: NSStatusBarButton) {
        guard let (id, entry) = entries.first(where: { $0.value.statusItem.button === sender }) else { return }
        if entry.popover.isShown {
            entry.popover.performClose(sender)
        } else {
            openDropdown(itemID: id)
        }
    }

    /// Whether a dropdown, a module's or the Combined one, is open.
    var isAnyDropdownOpen: Bool {
        entries.values.contains { $0.popover.isShown } || combined?.popover.isShown == true
    }

    /// Closes every open dropdown: one at a time, as a click on another Gauge item doesn't
    /// count as a click outside a transient popover.
    func closeAllDropdowns(_ sender: Any?) {
        forgetWaitingDropdown()
        for other in entries.values where other.popover.isShown {
            other.popover.performClose(sender)
        }
        if let combined, combined.popover.isShown { combined.popover.performClose(sender) }
    }
}
