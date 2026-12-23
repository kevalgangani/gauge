import GaugeCore
import GaugeUI
import OSLog
import Observation
import SwiftUI

/// The Welcome window's state: one row per menu bar item with its switch, and Launch at Login.
///
/// Nothing is saved until `finish()`, which writes the choices through `SettingsModel`, the
/// same path the Settings window uses, so the menu bar and an open Settings window follow.
@MainActor
@Observable
final class WelcomeModel {
    /// A row of the chooser.
    struct Row: Identifiable {
        /// The menu bar item's id.
        let id: String
        let title: LocalizedStringResource
        let subtitle: LocalizedStringResource
        let symbolName: String
        let tint: Color
        /// False when this Mac can't read the item: the row is greyed out and stays off.
        let isAvailable: Bool
    }

    /// The rows, in menu bar order.
    let rows: [Row]

    /// Whether Gauge should start at login. Applied by `finish()`.
    var launchAtLogin: Bool {
        didSet { launchAtLoginError = nil }
    }

    /// Why the login item couldn't be changed, shown under the Launch at Login row.
    private(set) var launchAtLoginError: String?

    private var choices: [String: Bool]

    @ObservationIgnored private let settingsModel: SettingsModel
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let loginItem: any LoginItemControlling

    private static let logger = Log.logger(category: "app")

    /// Creates the state for one showing of the window.
    ///
    /// The first time (`hasSeenWelcome` is false) an item starts as Welcome's own default,
    /// unless a choice for it is already saved, and Launch at Login starts on. Shown again, the
    /// switches start as the current settings.
    ///
    /// - Parameter unavailableItemIDs: items to treat as missing on this Mac, for demos.
    init(
        settingsModel: SettingsModel, settings: SettingsStore, loginItem: any LoginItemControlling,
        unavailableItemIDs: Set<String> = []
    ) {
        self.settingsModel = settingsModel
        self.settings = settings
        self.loginItem = loginItem
        let isFirstShowing = !settings.hasSeenWelcome
        var rows: [Row] = []
        var choices: [String: Bool] = [:]
        for item in WelcomeItem.all {
            let entry = unavailableItemIDs.contains(item.id) ? nil : settingsModel.entry(id: item.id)
            guard let entry else {
                if item.id != WelcomeItem.batteryID {
                    rows.append(Self.unavailableRow(item, in: settingsModel.features))
                }
                continue
            }
            rows.append(Self.row(item, entry.item))
            choices[item.id] = settings.isEnabled(
                itemID: item.id, default: isFirstShowing ? item.isOnByDefault : entry.item.defaultEnabled)
        }
        self.rows = rows
        self.choices = choices
        self.launchAtLogin = isFirstShowing || loginItem.isEnabled
    }

    /// Whether `row`'s switch is on. Always off for an unavailable row.
    func isOn(_ row: Row) -> Bool {
        choices[row.id] ?? false
    }

    /// Turns `row`'s switch on or off. Ignored for an unavailable row.
    func setOn(_ isOn: Bool, _ row: Row) {
        guard row.isAvailable else { return }
        choices[row.id] = isOn
    }

    /// True when every item is off, so no item would be in the menu bar.
    var showsNothing: Bool {
        !choices.values.contains(true)
    }

    /// Applies Launch at Login, saves the choices, shows them in the menu bar and records that
    /// Welcome has been seen.
    ///
    /// - Returns: false if the login item couldn't be changed. The switch then goes back to
    ///   what macOS has, the error is shown, nothing is saved and the window should stay open.
    func finish() -> Bool {
        guard applyLaunchAtLogin() else { return false }
        settingsModel.setEnabled(choices)
        settings.hasSeenWelcome = true
        return true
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

    private static func row(_ welcomeItem: WelcomeItem, _ item: MenuBarItem) -> Row {
        let appearance = SettingsPageAppearance.item(item)
        return Row(
            id: item.id, title: item.title, subtitle: welcomeItem.subtitle, symbolName: appearance.symbolName,
            tint: appearance.tint, isAvailable: true)
    }

    private static func unavailableRow(_ item: WelcomeItem, in features: [any Feature]) -> Row {
        let module = features.first { $0.featureID == item.featureID }
        return Row(
            id: item.id, title: item.title, subtitle: "Not available on this Mac", symbolName: item.symbolName,
            tint: module.map { type(of: $0).tint } ?? .gray, isAvailable: false)
    }
}
