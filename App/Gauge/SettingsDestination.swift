import GaugeCore
import GaugeUI
import SwiftUI

/// What the Settings window shows: a page and, for a module's, its tab.
enum SettingsDestination: Hashable {
    case general
    case module(FeatureID, SettingsTab)
    case combined
    case appSwitcher
    case copyText
    case clipboard
    case about

    /// A row of the sidebar.
    enum Page: Hashable {
        case general
        case module(FeatureID)
        case combined
        case appSwitcher
        case copyText
        case clipboard
        case about

        /// The page of the tool with `menuBarID`: Copy Text's for any id it doesn't know.
        static func tool(_ menuBarID: String) -> Page {
            menuBarID == "tool.clipboard" ? .clipboard : .copyText
        }
    }

    /// The page, whichever tab of it is open.
    var page: Page {
        switch self {
        case .general: .general
        case .module(let id, _): .module(id)
        case .combined: .combined
        case .appSwitcher: .appSwitcher
        case .copyText: .copyText
        case .clipboard: .clipboard
        case .about: .about
        }
    }
}

extension SettingsTab {
    /// The tab's name.
    var title: LocalizedStringResource {
        switch self {
        case .menuBar: "Menu Bar"
        case .dropdown: "Dropdown"
        case .alerts: "Alerts"
        case .options: "Options"
        }
    }
}

extension SettingsModel {
    /// The sidebar's order, which isn't the menu bar's: that one follows the features' own until the
    /// user moves an item.
    static let sidebarOrder: [FeatureID] = [
        "cpu", "gpu", "memory", "disk", "sensors", "network", "battery", "bluetooth", "clock", "sound", "keepAwake",
    ]

    /// The modules as the sidebar lists them.
    var sidebarModules: [Module] { Self.inSidebarOrder(modules, id: \.id) }

    /// `modules` in the sidebar's order; one that ``sidebarOrder`` doesn't name comes last.
    static func inSidebarOrder<Element>(_ modules: [Element], id: (Element) -> FeatureID) -> [Element] {
        ListOrder.arrange(modules, id: { id($0).rawValue }, savedOrder: sidebarOrder.map(\.rawValue))
    }

    /// Opens the Settings window at `destination`, or turns to it there.
    func open(_ destination: SettingsDestination) {
        self.destination = destination
        controller.openSettings()
    }

    /// Opens the Settings window at `page`, or turns to it there, as the sidebar does.
    func openPage(_ page: SettingsDestination.Page) {
        show(page)
        controller.openSettings()
    }

    /// Turns to `page`. A module opens at the tab that is open now when it has that one.
    func show(_ page: SettingsDestination.Page) {
        guard page != self.page else { return }
        switch page {
        case .general: destination = .general
        case .combined: destination = .combined
        case .appSwitcher: destination = .appSwitcher
        case .copyText: destination = .copyText
        case .clipboard: destination = .clipboard
        case .about: destination = .about
        case .module(let id):
            guard case .module(_, let tab) = destination else {
                destination = .module(id, .menuBar)
                return
            }
            destination = .module(id, tab)
        }
    }

    /// The tabs `module` has something for. Asks it for its rows: see ``tabs(of:)``.
    func tabsWithContent(of module: Module) -> [SettingsTab] {
        SettingsTab.allCases.filter { tab in
            switch tab {
            case .menuBar: true
            case .dropdown: hasDropdownTab(module)
            case .alerts: !limits(of: module).isEmpty || module.feature.settingsSections(in: .alerts) != nil
            case .options: hasOptions(module)
            }
        }
    }

    /// The tab of `module`'s page that is open: the one asked for, or the first when the module
    /// doesn't have it.
    func openTab(of module: Module) -> SettingsTab {
        guard case .module(module.id, let tab) = destination, tabs(of: module).contains(tab) else { return .menuBar }
        return tab
    }

    /// Whether what is open is a module's Dropdown tab, the only one that can make the window higher.
    var opensDropdownTab: Bool {
        guard case .module(let id, .dropdown) = destination else { return false }
        return moduleTabs[id]?.contains(.dropdown) ?? false
    }

    /// Whether the module's dropdown can be changed.
    func hasDropdownTab(_ module: Module) -> Bool {
        module.feature.dropdownCustomization.map { !$0.sections.isEmpty } ?? false
    }

    private func hasOptions(_ module: Module) -> Bool {
        module.feature.settingsSections(in: .options) != nil || !module.feature.shortcuts.isEmpty
            || !hasDropdownTab(module)
    }

    /// The module's items with a limit, one for each limit: items can share one. A limit that is
    /// saved under none of the items, such as that of every Bluetooth device, isn't listed: naming it
    /// after one of them would be wrong, so the module shows it among its own rows.
    func limits(of module: Module) -> [(item: MenuBarItem, rule: WarningRule)] {
        var unlisted = Set(module.entries.map(\.id))
        return module.entries.compactMap { entry in
            guard let rule = entry.item.warningRule, unlisted.remove(entry.item.warningSettingsID) != nil else {
                return nil
            }
            return (entry.item, rule)
        }
    }
}
