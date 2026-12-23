import AppKit
import GaugeUI
import SwiftUI

/// One line of the menu a right click on a menu bar item opens.
enum StatusItemMenuEntry {
    /// The module's own command, such as "Open Activity Monitor".
    case command(DropdownMenuItem)
    /// Opens the module's page in Settings, where its dropdown is arranged.
    case editDropdown
    /// A submenu of the item's styles, the one in use ticked.
    case changeStyle([StyleChoice], selectedID: StyleChoice.ID?)
    /// Pause Monitoring, or Resume Monitoring while paused.
    case pause(isPaused: Bool)
    /// Takes the item with this title out of the menu bar.
    case hide(String)
    case settings
    case quit
    case separator

    /// The line's title; "-" for a separator.
    var title: String {
        switch self {
        case .command(let command): String(localized: command.title)
        case .editDropdown: String(localized: "Edit Dropdown")
        case .changeStyle: String(localized: "Change Style")
        case .pause(isPaused: false): String(localized: "Pause Monitoring")
        case .pause(isPaused: true): String(localized: "Resume Monitoring")
        case .hide(let item): String(localized: "Hide \(item)")
        case .settings: String(localized: "Gauge Settings")
        case .quit: String(localized: "Quit Gauge")
        case .separator: "-"
        }
    }
}

/// What the lines of the menu do.
struct StatusItemMenuActions {
    var editDropdown: @MainActor () -> Void = {}
    var choose: @MainActor (StyleChoice) -> Void = { _ in }
    var togglePause: @MainActor () -> Void = {}
    var hide: @MainActor () -> Void = {}
    var openSettings: @MainActor () -> Void = {}
    var quit: @MainActor () -> Void = { NSApp.terminate(nil) }
}

/// Builds the menus of Gauge's menu bar items.
@MainActor
enum StatusItemMenu {
    /// The lines for one item, in order. What it has no use for is left out: a command it doesn't
    /// have, a dropdown that can't be edited, and Change Style with fewer than two styles.
    static func entries(
        command: DropdownMenuItem?, choices: [StyleChoice], selected: StyleChoice?, isPaused: Bool, itemTitle: String,
        canEditDropdown: Bool = true
    ) -> [StatusItemMenuEntry] {
        var item: [StatusItemMenuEntry] = []
        if let command { item.append(.command(command)) }
        if canEditDropdown { item.append(.editDropdown) }
        if choices.count > 1 { item.append(.changeStyle(choices, selectedID: selected?.id)) }
        if !item.isEmpty { item.append(.separator) }
        return item + [.pause(isPaused: isPaused), .hide(itemTitle), .separator, .settings, .quit]
    }

    /// `entries` as a menu that runs `actions`.
    static func menu(_ entries: [StatusItemMenuEntry], actions: StatusItemMenuActions) -> NSMenu {
        let menu = NSMenu()
        menu.items = entries.map { item($0, actions: actions) }
        return menu
    }

    private static func item(_ entry: StatusItemMenuEntry, actions: StatusItemMenuActions) -> NSMenuItem {
        let title = entry.title
        return switch entry {
        case .command(let command): ActionMenuItem(title: title, handler: command.action)
        case .editDropdown: ActionMenuItem(title: title, handler: actions.editDropdown)
        case .changeStyle(let choices, let selectedID):
            styles(title: title, choices: choices, selectedID: selectedID, choose: actions.choose)
        case .pause: ActionMenuItem(title: title, handler: actions.togglePause)
        case .hide: ActionMenuItem(title: title, handler: actions.hide)
        case .settings: ActionMenuItem(title: title, keyEquivalent: ",", handler: actions.openSettings)
        case .quit: ActionMenuItem(title: title, keyEquivalent: "q", handler: actions.quit)
        case .separator: .separator()
        }
    }

    private static func styles(
        title: String, choices: [StyleChoice], selectedID: StyleChoice.ID?,
        choose: @escaping @MainActor (StyleChoice) -> Void
    ) -> NSMenuItem {
        let submenu = NSMenu()
        submenu.items = choices.map { choice in
            let item = ActionMenuItem(title: String(localized: choice.name)) { choose(choice) }
            item.state = choice.id == selectedID ? .on : .off
            return item
        }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }
}

/// A menu item that runs a closure.
final class ActionMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    /// `keyEquivalent` is shown and used with the Command key.
    init(title: String, keyEquivalent: String = "", handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @MainActor @objc func run() {
        handler()
    }
}
