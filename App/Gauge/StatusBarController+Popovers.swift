import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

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
            restoreOwnModule(id)
            entry.popoverContent.dropdownDidClose(releasingOn: clock)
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

    /// Closes an open dropdown and gives focus back now, and not only once the dropdown is gone. For a window that
    /// gets the keyboard while the user's app stays the active one. Returns that app's process, as
    /// ``DropdownActivating/returnFocus()`` does, also for a dropdown that is closing already.
    func giveBackFocus() -> pid_t? {
        closeAllDropdowns(nil)
        return activator.returnFocus()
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

extension StatusBarController {
    /// Closes the open dropdown if it shows a module, a line of one or a block that is one of `stopped`: a
    /// module that stops while it is on screen was switched off, and isn't to be there any more.
    func closeDropdowns(showingAnyOf stopped: Set<FeatureID>) {
        let held = dropdownHolds.values.flatMap(\.modules.ids)
        let blocks = combined?.lifecycle.summarized.map(\.featureID) ?? []
        if !stopped.isDisjoint(with: held + blocks) { closeAllDropdowns(nil) }
    }
}

// MARK: - Making and opening a dropdown

extension StatusBarController {
    /// A transient popover sized to its SwiftUI content, so it is never taller than the
    /// dropdown; ``DropdownPopoverController`` animates size changes while it is shown.
    func makePopover(for feature: any Feature, itemID: String)
        -> (DropdownPopover, DropdownPopoverController)
    {
        let popover = DropdownPopover()
        popover.delegate = self
        let content = ownContent(of: feature, itemID: itemID, in: popover)
        let controller = DropdownPopoverController(content: NSHostingController(rootView: content), popover: popover)
        return (popover, controller)
    }

    /// Ids of the items whose dropdown is open; at most one.
    var shownDropdownIDs: [String] {
        displayedItemIDs.filter { entries[$0]?.popover.isShown == true }
    }

    /// Opens the dropdown of the instance `id`, closing any other: on its own module, or on the module
    /// `featureID`, a related one. Returns false when there is nothing to open it at, or the module is off.
    /// An item that has no place in the menu bar yet gets it as soon as it has one, and one that is closing
    /// opens again. A module switched off by then leads to its Settings, as it does at once.
    @discardableResult
    func openDropdown(itemID id: String, showing featureID: FeatureID? = nil) -> Bool {
        // AppKit raises an exception for a popover at a view without a window.
        guard let entry = entries[id], let button = entry.statusItem.button, button.window != nil else { return false }
        guard let feature = featureID.map(moduleOn) ?? entry.feature else { return false }
        guard !entry.popover.isOpen else { return true }
        let openLater: @MainActor () -> Void = { [weak self] in
            guard let self, !self.openDropdown(itemID: id, showing: featureID), let featureID else { return }
            self.openSettings(at: .module(featureID))
        }
        guard !entry.popover.isClosing else {
            openOnceClosed(entry.popover, open: openLater)
            return true
        }
        guard Self.hasPlace(entry.statusItem) else {
            openOncePlaced({ [weak self] in self?.entries[id]?.statusItem }, open: openLater)
            return true
        }
        // One dropdown at a time: a click on another Gauge item doesn't count as a click
        // outside a transient popover, so the open one is closed here.
        closeAllDropdowns(button)
        // Not only another module than the item's own: one asked for before may never have shown.
        entry.popoverContent.reopen(rebuilding: feature !== moduleShown(inDropdownOf: id)) {
            setModule(feature, inDropdownOf: id)
        }
        // Cap the dropdown for the screen this status item is on, not the main screen.
        // Set synchronously on the root view so the popover opens at its final size.
        // History is checked again on every open: the store opens after launch.
        entry.popoverContent.setRootView(
            entry.popoverContent.content.rootView.with {
                $0.visibleHeight = button.window?.screen?.visibleFrame.height
                $0.history = historySource(for: feature)
                $0.samplingInterval = samplingInterval
            })
        // Started before the dropdown shows, so the lines of related modules are there at once.
        runModules(shownIn: entry.popover, with: feature)
        DropdownActivation.open(with: activator) {
            entry.popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        } window: {
            entry.popover.contentViewController?.view.window
        }
        return true
    }
}
