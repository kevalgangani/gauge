import AppKit
import GaugeCore
import GaugeUI

/// What a menu bar item's menu and dropdown change in Settings. ``SettingsModel`` provides them,
/// so a change made here follows the same rules as one made in the window.
struct MenuBarItemActions {
    /// Takes the instance with an id out of the menu bar.
    var hide: @MainActor (String) -> Void = { _ in }
    /// Draws the instance with an id in a style.
    var choose: @MainActor (StyleChoice, String) -> Void = { _, _ in }
    /// Opens Settings on the Dropdown tab of a module's page.
    var editDropdown: @MainActor (FeatureID) -> Void = { _ in }
    /// Opens Settings at a page.
    var openSettingsPage: @MainActor (SettingsDestination.Page) -> Void = { _ in }
}

// MARK: - The right-click menu

extension StatusBarController {
    /// Makes `button` open the menu on a right click or Control-click, and the dropdown on a click
    /// as before. VoiceOver, which has no right click, gets the menu as an action.
    func addMenu(to button: NSStatusBarButton) {
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        // Asking for the right button returns what the button reacted to until now.
        let clicks = NSEvent.EventTypeMask(rawValue: UInt64(button.sendAction(on: .rightMouseUp)))
        button.sendAction(on: clicks.union(.rightMouseUp))
        let action = NSAccessibilityCustomAction(name: String(localized: "Show Menu")) { [weak self, weak button] in
            guard let self, let button, let id = self.instanceID(of: button) else { return false }
            self.showMenu(instanceID: id)
            return true
        }
        button.setAccessibilityCustomActions([action])
    }

    /// The instance, or the Combined item, whose status item has `button`.
    private func instanceID(of button: NSStatusBarButton) -> String? {
        if combined?.statusItem.button === button { return MenuBarInstanceID.combinedID }
        return entries.first { $0.value.statusItem.button === button }?.key
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        guard let id = instanceID(of: sender) else { return }
        if NSApp.currentEvent?.opensMenu == true {
            showMenu(instanceID: id)
        } else if id == MenuBarInstanceID.combinedID {
            combinedClicked(sender)
        } else {
            togglePopover(sender)
        }
    }

    /// Opens the menu under the status item, as macOS does for one that has nothing but a menu.
    private func showMenu(instanceID id: String) {
        guard let statusItem = entries[id]?.statusItem ?? combined?.statusItem else { return }
        closeAllDropdowns(nil)
        statusItem.menu = StatusItemMenu.menu(menuEntries(instanceID: id), actions: menuActions(instanceID: id))
        // Returns when the menu has closed. Without the menu a click opens the dropdown again.
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    /// The lines of the menu of an instance or of the Combined item.
    func menuEntries(instanceID id: String) -> [StatusItemMenuEntry] {
        guard let entry = entries[id], let item = entry.feature.menuBarItems.first(where: { $0.id == entry.itemID })
        else {
            return StatusItemMenu.entries(
                command: nil, choices: [], selected: nil, isPaused: pause.isPaused,
                itemTitle: String(localized: "Combined"), canEditDropdown: false)
        }
        let items = entry.feature.menuBarItems
        // Settings lists some items as styles of another one, whose name and styles they share.
        let listed = items.first { $0.id == item.presentedUnder } ?? item
        let choices = StyleChoices.choices(for: listed, among: items)
        let style = item.options(in: settings, instanceID: id).style
        return StatusItemMenu.entries(
            command: entry.feature.menuItems(for: entry.itemID).first, choices: choices,
            selected: StyleChoices.selected(itemID: item.id, style: style, in: choices, items: items),
            isPaused: pause.isPaused, itemTitle: String(localized: listed.title),
            canEditDropdown: entry.feature.dropdownCustomization != nil)
    }

    /// What the lines of ``menuEntries(instanceID:)`` do.
    func menuActions(instanceID id: String) -> StatusItemMenuActions {
        let featureID = entries[id]?.feature.featureID
        let page: SettingsDestination.Page = featureID.map { .module($0) } ?? .combined
        return StatusItemMenuActions(
            editDropdown: { [weak self] in
                if let featureID { self?.itemActions.editDropdown(featureID) }
            },
            choose: { [weak self] in self?.itemActions.choose($0, id) },
            togglePause: { [weak self] in self?.pause.toggle() },
            hide: { [weak self] in self?.hideItem(id) },
            openSettings: { [weak self] in self?.openSettings(at: page) })
    }

    /// Takes an instance or the Combined item out of the menu bar, closing its dropdown first.
    func hideItem(_ id: String) {
        closeAllDropdowns(nil)
        itemActions.hide(id)
    }
}

extension NSEvent {
    /// Whether this click asks for a menu: with the right button, or with Control held down.
    fileprivate var opensMenu: Bool {
        switch type {
        case .rightMouseDown, .rightMouseUp: true
        case .leftMouseDown, .leftMouseUp: modifierFlags.contains(.control)
        default: false
        }
    }
}
