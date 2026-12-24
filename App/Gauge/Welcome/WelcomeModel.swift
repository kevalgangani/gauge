import GaugeCore
import GaugeUI
import Observation
import SwiftUI

/// The Welcome window's state: one card per module with its switch, and Launch at Login.
///
/// Nothing is saved until `finish()`, which writes the choices through `SettingsModel`, the
/// same path the Settings window uses, so the menu bar and an open Settings window follow.
@MainActor
@Observable
final class WelcomeModel {
    /// A card of the chooser.
    struct Row: Identifiable {
        /// The module's id.
        let id: FeatureID
        let appearance: SettingsPageAppearance
        let subtitle: LocalizedStringResource
        /// False when this Mac has nothing to show for it: the card is greyed out and stays off.
        let isAvailable: Bool
        fileprivate let item: WelcomeItem
    }

    /// Whether Gauge should start at login. Applied by `finish()`.
    var launchAtLogin: Bool {
        get { wantsLaunchAtLogin }
        set {
            wantsLaunchAtLogin = newValue
            isLaunchAtLoginTouched = true
            login.dismissError()
        }
    }

    /// Why the login item couldn't be changed, shown under the cards.
    var launchAtLoginError: String? { login.error }

    /// Changes the login item, and says why macOS refused.
    private let login: LaunchAtLogin
    private var wantsLaunchAtLogin: Bool
    private var isLaunchAtLoginTouched = false
    /// The switches the user has changed.
    private var switches: [FeatureID: Bool] = [:]
    /// Runs what is chosen, so the strip shows its readings.
    @ObservationIgnored private var hold: ModuleHold?
    /// Lets Bluetooth look for devices: until it has found one it has nothing to choose.
    @ObservationIgnored private var devices: PreviewedDetail?

    /// The first time, an item starts as Welcome's own default, unless a choice for it is already
    /// saved, and Launch at Login starts on. Shown again, the switches start as the current settings.
    @ObservationIgnored private let isFirstShowing: Bool
    @ObservationIgnored let settingsModel: SettingsModel
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let unavailableItemIDs: Set<String>

    /// Creates the state for one showing of the window.
    ///
    /// - Parameter unavailableItemIDs: menu bar items to treat as missing on this Mac, for demos.
    init(
        settingsModel: SettingsModel, settings: SettingsStore, loginItem: any LoginItemControlling,
        unavailableItemIDs: Set<String> = []
    ) {
        self.settingsModel = settingsModel
        self.settings = settings
        self.unavailableItemIDs = unavailableItemIDs
        let login = LaunchAtLogin(item: loginItem)
        self.login = login
        self.isFirstShowing = !settings.hasSeenWelcome
        self.wantsLaunchAtLogin = !settings.hasSeenWelcome || login.isOn
    }

    // MARK: - Cards

    /// The cards, in the sidebar's order. Bluetooth's changes when a device is found.
    var rows: [Row] {
        WelcomeItem.all.compactMap(row)
    }

    private func row(_ item: WelcomeItem) -> Row? {
        if case .combined = item.shows {
            return Row(id: item.id, appearance: .combined, subtitle: item.subtitle, isAvailable: true, item: item)
        }
        guard let feature = feature(item) else { return nil }
        // One that has nothing to turn on has no switch, such as Bluetooth without a device.
        let isAvailable = !chosen(item).isEmpty
        guard isAvailable || item.id != WelcomeItem.batteryID else { return nil }
        return Row(
            id: item.id, appearance: .module(feature), subtitle: subtitle(item, isAvailable: isAvailable),
            isAvailable: isAvailable, item: item)
    }

    private func subtitle(_ item: WelcomeItem, isAvailable: Bool) -> LocalizedStringResource {
        guard isAvailable else {
            if case .devices = item.shows { return "No device connected yet" }
            return "Not available on this Mac"
        }
        guard let without = item.subtitleWithout, !entries(item).contains(where: { $0.id == without.itemID }) else {
            return item.subtitle
        }
        return without.subtitle
    }

    private func feature(_ item: WelcomeItem) -> (any Feature)? {
        settingsModel.features.first { $0.featureID == item.id }
    }

    /// The module's menu bar items on this Mac.
    private func entries(_ item: WelcomeItem) -> [SettingsModel.Entry] {
        settingsModel.entries.filter { $0.feature.featureID == item.id && !unavailableItemIDs.contains($0.id) }
    }

    /// Whether `row`'s switch is on. Always off for an unavailable one.
    func isOn(_ row: Row) -> Bool {
        row.isAvailable && (switches[row.id] ?? startsOn(row.item))
    }

    /// Turns `row`'s switch on or off. Ignored for an unavailable one.
    func setOn(_ isOn: Bool, _ row: Row) {
        guard row.isAvailable else { return }
        switches[row.id] = isOn
        if hold != nil { holdChosen() }
    }

    /// True when every switch is off, so nothing would be in the menu bar.
    var showsNothing: Bool {
        !rows.contains(where: isOn)
    }

    private func startsOn(_ item: WelcomeItem) -> Bool {
        if case .combined = item.shows { return settingsModel.combined.isEnabled }
        return settingsModel.isModuleEnabled(item.id) && !shown(item).isEmpty
    }

    /// The module's items in the menu bar, or that Welcome would put there the first time.
    private func shown(_ item: WelcomeItem) -> [SettingsModel.Entry] {
        entries(item).filter { entry in
            guard isFirstShowing else { return settingsModel.isEnabled(entry.item) }
            var isDefault = false
            if case .item(let id) = item.shows { isDefault = item.isOnByDefault && id == entry.id }
            return settings.isEnabled(itemID: entry.id, default: isDefault)
        }
    }

    /// The items a switch that is on stands for: those shown now, else those Welcome hid when it was
    /// turned off, else the module's main one. Never a device that isn't connected, unless it is in the
    /// menu bar already.
    private func chosen(_ item: WelcomeItem) -> [SettingsModel.Entry] {
        let shown = shown(item)
        guard shown.isEmpty else { return shown }
        let present = entries(item).filter(\.item.isPresent)
        let hidden = settings.itemsHiddenByWelcome(item.id)
        let hadBefore = present.filter { hidden.contains($0.id) }
        guard hadBefore.isEmpty else { return hadBefore }
        return switch item.shows {
        // A Mac can lack the main one, such as a temperature sensor, and have another.
        case .item(let id): entries(item).first { $0.id == id }.map { [$0] } ?? Array(present.prefix(1))
        case .devices: present
        case .combined: []
        }
    }

    // MARK: - What Continue saves

    /// What the switches change. The strip shows the menu bar with it, and ``finish()`` saves it.
    var choices: MenuBarChoices {
        var choices = MenuBarChoices()
        // They have no card, so their own default would put them in the menu bar unasked.
        if isFirstShowing { for id in unavailableItemIDs { choices.items[id] = false } }
        for row in rows where row.isAvailable {
            let isOn = isOn(row)
            // Shown again, a switch nobody touched leaves everything as it is. The first time all are
            // written, so later changes to an item's default don't move it.
            guard isFirstShowing || isOn != startsOn(row.item) else { continue }
            if case .combined = row.item.shows {
                if isOn != settingsModel.combined.isEnabled { choices.isCombinedOn = isOn }
            } else if isOn {
                if !settings.isModuleEnabled(row.id) { choices.modules[row.id] = true }
                for entry in chosen(row.item) { choices.items[entry.id] = true }
            } else {
                hide(row.item, in: &choices)
            }
        }
        return choices
    }

    private func hide(_ item: WelcomeItem, in choices: inout MenuBarChoices) {
        // One that is off until it is wanted, such as Clock, goes off as a whole. The others stay on:
        // Combined, shortcuts and other modules' dropdowns can show them without an item.
        guard feature(item).map({ type(of: $0).isOnByDefault }) ?? true else {
            choices.modules[item.id] = false
            return
        }
        // The items of a module that is off aren't in the menu bar, and come back with it.
        guard settingsModel.isModuleEnabled(item.id) else { return }
        for entry in shown(item) { choices.items[entry.id] = false }
        if isFirstShowing, case .item(let id) = item.shows { choices.items[id] = false }
    }

    /// The menu bar as Continue makes it, left to right.
    var instances: [MenuBarInstance] {
        // Reading the entries makes the strip follow a device that comes or goes.
        _ = settingsModel.entries.count
        return MenuBarLayout.instances(features: settingsModel.features, settings: settings, choosing: choices)
    }

    /// What Combined shows then.
    var combinedEntries: [CombinedLabelEntry] {
        CombinedLayout.labelEntries(features: settingsModel.features, settings: settings, choosing: choices)
    }

    // MARK: - While the window is open

    /// Takes readings for the strip and looks for Bluetooth devices, until ``stop()``.
    func start() {
        holdChosen()
        for item in WelcomeItem.all {
            guard case .devices = item.shows, let feature = feature(item), feature.isAvailable else { continue }
            let detail = PreviewedDetail(feature: feature, controller: settingsModel.controller)
            // Also with the module off: a device that is there is what it can be turned on for.
            detail.isOn = true
            detail.isRead = !settingsModel.isPaused
            detail.isInWindow = true
            devices = detail
        }
    }

    /// The window is gone.
    func stop() {
        hold = nil
        devices?.isInWindow = false
        devices = nil
    }

    private func holdChosen() {
        let chosen = rows.filter(isOn).map(\.id)
        // Combined can show a module whose own card is off.
        let shown = chosen.contains(WelcomeItem.combinedID) ? combinedEntries.map(\.feature.featureID) : []
        // The new hold comes before the old one goes, so nothing is stopped in between.
        hold = settingsModel.controller.holdRunning(Set(chosen + shown), evenIfOff: true)
    }

    // MARK: - Continue

    /// Applies Launch at Login, saves the choices, shows them in the menu bar and records that
    /// Welcome has been seen.
    ///
    /// - Returns: false if the login item couldn't be changed. The switch then goes back to
    ///   what macOS has, the error is shown, nothing is saved and the window should stay open.
    func finish() -> Bool {
        guard applyLaunchAtLogin() else { return false }
        let choices = choices
        let hidden = hiddenItems(with: choices)
        for (id, isOn) in choices.modules { settings.setModuleEnabled(isOn, id) }
        settingsModel.setEnabled(choices.items)
        if let isCombinedOn = choices.isCombinedOn { settingsModel.combined.setEnabled(isCombinedOn) }
        // Afterwards: a change to a module's items ends what was remembered of them.
        for (id, items) in hidden { settings.setItemsHiddenByWelcome(items, id) }
        settings.hasSeenWelcome = true
        settingsModel.controller.stopWaitingForWelcome()
        return true
    }

    /// The items to bring back with their card, of each module that `choices` hide or show: those hidden
    /// with it, and those hidden before that weren't there when it was turned on, such as a device.
    private func hiddenItems(with choices: MenuBarChoices) -> [FeatureID: [String]] {
        guard !isFirstShowing else { return [:] }
        var hidden: [FeatureID: [String]] = [:]
        for item in WelcomeItem.all {
            let before = settings.itemsHiddenByWelcome(item.id)
            let shown = shown(item).map(\.id)
            if !shown.isEmpty, shown.allSatisfy({ choices.items[$0] == false }) {
                hidden[item.id] = shown + before.filter { !shown.contains($0) }
            } else if entries(item).contains(where: { choices.items[$0.id] == true }) {
                hidden[item.id] = before.filter { choices.items[$0] != true }
            }
        }
        return hidden
    }

    private func applyLaunchAtLogin() -> Bool {
        // Shown again and not touched, it stays what the user may have made of it in System Settings.
        guard isFirstShowing || isLaunchAtLoginTouched else { return true }
        login.refresh()
        guard wantsLaunchAtLogin != login.isOn else { return true }
        let isDone = login.set(wantsLaunchAtLogin)
        if !isDone { wantsLaunchAtLogin = login.isOn }
        return isDone
    }
}
