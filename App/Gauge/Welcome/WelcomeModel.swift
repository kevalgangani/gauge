import GaugeCore
import GaugeUI
import OSLog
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
        didSet { launchAtLoginError = nil }
    }

    /// Why the login item couldn't be changed, shown under the Launch at Login row.
    private(set) var launchAtLoginError: String?

    /// The switches the user has changed.
    private var choices: [FeatureID: Bool] = [:]
    /// Runs what is chosen, so the strip shows its readings.
    @ObservationIgnored private var hold: ModuleHold?
    /// Lets Bluetooth look for devices: until it has found one it has nothing to choose.
    @ObservationIgnored private var devices: PreviewedDetail?

    /// The first time, an item starts as Welcome's own default, unless a choice for it is already
    /// saved, and Launch at Login starts on. Shown again, the switches start as the current settings.
    @ObservationIgnored private let isFirstShowing: Bool
    @ObservationIgnored private let settingsModel: SettingsModel
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let loginItem: any LoginItemControlling
    @ObservationIgnored private let unavailableItemIDs: Set<String>

    private static let logger = Log.logger(category: "app")

    /// Creates the state for one showing of the window.
    ///
    /// - Parameter unavailableItemIDs: menu bar items to treat as missing on this Mac, for demos.
    init(
        settingsModel: SettingsModel, settings: SettingsStore, loginItem: any LoginItemControlling,
        unavailableItemIDs: Set<String> = []
    ) {
        self.settingsModel = settingsModel
        self.settings = settings
        self.loginItem = loginItem
        self.unavailableItemIDs = unavailableItemIDs
        self.isFirstShowing = !settings.hasSeenWelcome
        self.launchAtLogin = !settings.hasSeenWelcome || loginItem.isEnabled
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
        let isAvailable = !entries(item).isEmpty
        guard isAvailable || item.id != WelcomeItem.batteryID else { return nil }
        let subtitle: LocalizedStringResource =
            switch item.shows {
            case _ where isAvailable: item.subtitle
            case .devices: "No device connected yet"
            case .item, .combined: "Not available on this Mac"
            }
        return Row(
            id: item.id, appearance: .module(feature), subtitle: subtitle, isAvailable: isAvailable, item: item)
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
        row.isAvailable && (choices[row.id] ?? startsOn(row.item))
    }

    /// Turns `row`'s switch on or off. Ignored for an unavailable one.
    func setOn(_ isOn: Bool, _ row: Row) {
        guard row.isAvailable else { return }
        choices[row.id] = isOn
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

    /// The items a switch that is on stands for.
    private func chosen(_ item: WelcomeItem) -> [SettingsModel.Entry] {
        let shown = shown(item)
        guard shown.isEmpty else { return shown }
        let entries = entries(item)
        switch item.shows {
        case .item(let id): return entries.filter { $0.id == id }
        case .devices:
            let connected = entries.filter(\.item.isPresent)
            return connected.isEmpty ? entries : connected
        case .combined: return []
        }
    }

    // MARK: - The strip

    /// What the choices put in the menu bar, in its order, Combined last.
    var previews: [WelcomePreview] {
        let chosenRows = rows.filter(isOn)
        let ids = Set(chosenRows.flatMap { chosen($0.item) }.map(\.id))
        let items = settingsModel.entries.filter { ids.contains($0.id) }
            .map { WelcomePreview(id: $0.id, content: .item($0.item, $0.item.options(in: settings))) }
        guard chosenRows.contains(where: { $0.id.rawValue == MenuBarInstanceID.combinedID }) else { return items }
        return items + [
            WelcomePreview(id: MenuBarInstanceID.combinedID, content: .combined(settingsModel.combined.labelEntries))
        ]
    }

    /// Takes readings for the strip and looks for Bluetooth devices, until ``stop()``.
    func start() {
        holdChosen()
        for item in WelcomeItem.all {
            guard case .devices = item.shows, let feature = feature(item), feature.isAvailable else { continue }
            let detail = PreviewedDetail(feature: feature, controller: settingsModel.controller)
            detail.isOn = settingsModel.isModuleEnabled(item.id)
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
        // The new hold comes before the old one goes, so nothing is stopped in between.
        hold = settingsModel.controller.holdRunning(Set(rows.filter(isOn).map(\.id)))
    }

    // MARK: - Continue

    /// Applies Launch at Login, saves the choices, shows them in the menu bar and records that
    /// Welcome has been seen.
    ///
    /// - Returns: false if the login item couldn't be changed. The switch then goes back to
    ///   what macOS has, the error is shown, nothing is saved and the window should stay open.
    func finish() -> Bool {
        guard applyLaunchAtLogin() else { return false }
        var items: [String: Bool] = [:]
        var combined: Bool?
        for row in rows where row.isAvailable {
            let isOn = isOn(row)
            // Shown again, a switch nobody touched leaves everything as it is. The first time all are
            // written, so later changes to an item's default don't move it.
            guard isFirstShowing || isOn != startsOn(row.item) else { continue }
            if case .combined = row.item.shows {
                combined = isOn
            } else {
                items.merge(save(isOn, row.item)) { $1 }
            }
        }
        settingsModel.setEnabled(items)
        if let combined, combined != settingsModel.combined.isEnabled { settingsModel.combined.setEnabled(combined) }
        settings.hasSeenWelcome = true
        return true
    }

    /// Switches the module of `item` where that is needed, and returns which of its items to show or
    /// hide.
    private func save(_ isOn: Bool, _ item: WelcomeItem) -> [String: Bool] {
        if isOn {
            if !settings.isModuleEnabled(item.id) { settings.setModuleEnabled(true, item.id) }
            return Dictionary(uniqueKeysWithValues: chosen(item).map { ($0.id, true) })
        }
        // One that is off until it is wanted, such as Clock, goes off as a whole. The others stay on:
        // Combined, shortcuts and other modules' dropdowns can show them without an item.
        guard feature(item).map({ type(of: $0).isOnByDefault }) ?? true else {
            settings.setModuleEnabled(false, item.id)
            return [:]
        }
        var hidden = Dictionary(uniqueKeysWithValues: shown(item).map { ($0.id, false) })
        if isFirstShowing, case .item(let id) = item.shows { hidden[id] = false }
        return hidden
    }

    private func applyLaunchAtLogin() -> Bool {
        guard launchAtLogin != loginItem.isEnabled else { return true }
        do {
            try loginItem.setEnabled(launchAtLogin)
            return true
        } catch {
            Self.logger.error("Launch at login change failed: \(error.localizedDescription, privacy: .public)")
            launchAtLogin = loginItem.isEnabled
            launchAtLoginError = error.localizedDescription
            return false
        }
    }
}

/// Something in the menu bar as Welcome's choices make it.
struct WelcomePreview: Identifiable {
    enum Content {
        case item(MenuBarItem, MenuBarOptions)
        case combined([CombinedLabelEntry])
    }

    let id: String
    let content: Content
}
