import AppKit
import GaugeUI
import HotkeyKit
import Observation

/// The menu bar icon of a ``MenuBarTool``. A click opens the tool's menu, with a line that opens Settings
/// below it.
@MainActor
final class ToolStatusItem: NSObject, NSMenuDelegate {
    let statusItem: NSStatusItem

    private let tool: any MenuBarTool
    private let hotkey: @MainActor (String) -> Hotkey?
    private let openSettings: @MainActor () -> Void

    /// Adds the icon to the left of the existing items. `hotkey` gives the keys recorded for a shortcut's id,
    /// and `openSettings` opens the tool's page.
    init(
        tool: any MenuBarTool, hotkey: @escaping @MainActor (String) -> Hotkey?,
        openSettings: @escaping @MainActor () -> Void
    ) {
        self.tool = tool
        self.hotkey = hotkey
        self.openSettings = openSettings
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        let name = String(localized: tool.menuBarTitle)
        statusItem.button?.image = NSImage(systemSymbolName: tool.menuBarSymbolName, accessibilityDescription: name)
        statusItem.button?.setAccessibilityLabel(name)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    /// Takes the icon out of the menu bar.
    func remove() {
        NSStatusBar.system.removeStatusItem(statusItem)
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
        toolItem = ToolStatusItem(
            tool: tool, hotkey: { HotkeyCenter.shared.hotkey(named: $0) },
            openSettings: { [weak self] in self?.openSettings(at: .copyText) })
        logCreation(tool.menuBarID)
    }

    /// Fills the menu bar again, and has Settings list its items again, each time the tool or its
    /// icon is switched on or off.
    func followTool() {
        withObservationTracking {
            _ = tool?.isInMenuBar
            _ = tool?.isEnabled
        } onChange: { [weak self] in
            // The switch has its new value only after this.
            Task { @MainActor in
                guard let self else { return }
                self.followTool()
                self.reload()
                self.onItemsChange?()
            }
        }
    }
}
