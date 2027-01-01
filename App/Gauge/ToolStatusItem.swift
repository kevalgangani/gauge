import AppKit
import GaugeUI
import HotkeyKit
import Observation

/// The menu bar icon of a ``MenuBarTool``. A click opens the tool's menu, with a line that opens Settings
/// below it. With a ``MenuBarTool/primaryAction`` a click runs that, and a right click or Control-click
/// opens the menu.
@MainActor
final class ToolStatusItem: NSObject, NSMenuDelegate {
    let statusItem: NSStatusItem

    private let tool: any MenuBarTool
    private let hotkey: @MainActor (String) -> Hotkey?
    private let openSettings: @MainActor () -> Void
    private let openMenu: @MainActor (NSStatusItem) -> Void
    private let closeDropdowns: @MainActor () -> Void

    /// Adds the icon to the left of the existing items. `hotkey` gives the keys recorded for a shortcut's id,
    /// `openSettings` opens the tool's page, and `openMenu` the menu that the icon was just given.
    /// `closeDropdowns` closes the dropdowns of other items, for which a click here isn't one outside of them.
    init(
        tool: any MenuBarTool, hotkey: @escaping @MainActor (String) -> Hotkey?,
        openSettings: @escaping @MainActor () -> Void,
        openMenu: @escaping @MainActor (NSStatusItem) -> Void = { $0.button?.performClick(nil) },
        closeDropdowns: @escaping @MainActor () -> Void = {}
    ) {
        self.tool = tool
        self.hotkey = hotkey
        self.openSettings = openSettings
        self.openMenu = openMenu
        self.closeDropdowns = closeDropdowns
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        let name = String(localized: tool.menuBarTitle)
        statusItem.button?.image = NSImage(systemSymbolName: tool.menuBarSymbolName, accessibilityDescription: name)
        statusItem.button?.setAccessibilityLabel(name)
        if tool.primaryAction == nil {
            statusItem.menu = makeMenu()
        } else if let button = statusItem.button {
            reactToClicks(on: button)
        }
        updateDimming()
    }

    /// Dims the icon, or no longer, as the tool says.
    func updateDimming() {
        statusItem.button?.appearsDisabled = tool.isMenuBarDimmed
    }

    /// Takes the icon out of the menu bar.
    func remove() {
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    // MARK: Clicks

    /// Tells a click from one that asks for the menu, which macOS doesn't for an icon with a menu of its
    /// own. VoiceOver, which has no right click, gets the menu as an action.
    private func reactToClicks(on button: NSStatusBarButton) {
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        let action = NSAccessibilityCustomAction(name: String(localized: "Show Menu")) { [weak self] in
            guard let self else { return false }
            self.showMenu()
            return true
        }
        button.setAccessibilityCustomActions([action])
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.opensMenu != true, let run = tool.primaryAction {
            closeDropdowns()
            run()
        } else {
            showMenu()
        }
    }

    /// Opens the menu under the icon, as macOS does for one that has nothing but a menu.
    private func showMenu() {
        statusItem.menu = makeMenu()
        // Returns when the menu has closed. Without the menu a click runs the primary action again.
        openMenu(statusItem)
        statusItem.menu = nil
    }

    // MARK: The menu

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }

    /// However the menu was opened, also by macOS itself.
    func menuWillOpen(_ menu: NSMenu) {
        closeDropdowns()
    }

    /// Lists what the tool offers now.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let entries = tool.menu
        menu.items = entries.map(item(for:))
        if !entries.isEmpty { menu.addItem(.separator()) }
        let settings = StatusItemMenu.menu([.settings], actions: StatusItemMenuActions(openSettings: openSettings))
        for item in settings.items {
            settings.removeItem(item)
            menu.addItem(item)
        }
    }

    private func item(for entry: ToolMenuEntry) -> NSMenuItem {
        switch entry {
        case .action(let title, let shortcutID, let run):
            let item = ActionMenuItem(title: title, handler: run)
            if let shortcutID { hotkey(shortcutID)?.show(in: item) }
            return item
        case .header(let title): return .sectionHeader(title: title)
        case .separator: return .separator()
        }
    }
}

extension StatusBarController {
    /// Adds the tool's icon to the left of the existing items.
    func createToolItem(_ tool: any MenuBarTool) {
        let id = tool.menuBarID
        toolItems[id] = ToolStatusItem(
            tool: tool, hotkey: { HotkeyCenter.shared.hotkey(named: $0) },
            openSettings: { [weak self] in self?.openTool(id) },
            openMenu: { [weak self] in self?.openMenu($0) },
            closeDropdowns: { [weak self] in self?.closeAllDropdowns(nil) })
        logCreation(id)
    }

    /// Keeps the tools' icons as the tools say, from now on.
    func followTools() {
        followSwitches()
        tools.map(\.menuBarID).forEach(followDimming)
    }

    /// Fills the menu bar again, and has Settings list its items again, each time a tool or its
    /// icon is switched on or off.
    private func followSwitches() {
        withObservationTracking {
            for tool in tools {
                _ = tool.isInMenuBar
                _ = tool.isEnabled
            }
        } onChange: { [weak self] in
            // The switch has its new value only after this.
            Task { @MainActor in
                guard let self else { return }
                self.followSwitches()
                self.reload()
                self.onItemsChange?()
            }
        }
    }

    /// Dims the icon of the tool with `menuBarID`, or no longer, each time the tool says so. Nothing else
    /// changes for it.
    private func followDimming(ofTool menuBarID: String) {
        withObservationTracking {
            _ = tools.first { $0.menuBarID == menuBarID }?.isMenuBarDimmed
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.followDimming(ofTool: menuBarID)
                self?.toolItems[menuBarID]?.updateDimming()
            }
        }
    }
}
