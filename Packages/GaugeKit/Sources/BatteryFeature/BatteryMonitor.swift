import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

/// Charge, history, health and power of the internal battery, and the apps using the most
/// energy. A Mac without a battery doesn't have this module.
///
/// Follows `CPUFeature`'s layout: `Reader/` turns IOKit readings into snapshots,
/// `Model/` holds observable state updated once per sampler tick, `Views/` render it.
public final class BatteryMonitor: Feature {
    /// Stable identifier, `"battery"`.
    public static let id: FeatureID = "battery"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("Battery", bundle: .batteryFeature)
    /// SF Symbol shown in Settings, `"battery.100percent"`.
    public static let symbolName = "gauge.battery.full"
    /// Colour of its tile in Settings.
    public static let tint = Color.green
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource(
        "Charge level, health and time remaining.", bundle: .batteryFeature)

    /// The Battery pane of System Settings, which "Open Battery Settings" opens.
    static let batterySettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")
        ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")

    private static let logger = Log.logger(category: "battery")

    /// The feature's observable state.
    let model: BatteryModel
    /// The apps using the most energy, for the open dropdown.
    let energy: EnergyModel
    /// The Battery options.
    let preferences: BatteryPreferences
    /// The dropdown's sections, colours and apps row, edited in Edit Dropdown.
    public let dropdownCustomization: DropdownCustomization?
    /// Whether this Mac has a battery, checked once: it is read on every render path.
    public let isAvailable: Bool
    private let settings: SettingsStore
    private var subscription: SamplerSubscription?
    private var openDetails = DetailOpenCount()
    private var openPreviews = DetailOpenCount()
    /// Whether the dropdown is open, which lists the apps using the most energy.
    var isDetailOpen: Bool { openDetails.isOpen || openPreviews.isOpen }
    /// Whether the list of apps stays live: not for the picture in Settings alone.
    var isDropdownOpen: Bool { openDetails.isOpen }
    /// Lets history take each sample once.
    private var historyFreshness = HistoryFreshness()

    /// Creates the feature. Pass custom readers only in tests or previews.
    public convenience init(reader: any BatteryReading = SystemBatteryReader()) {
        self.init(reader: reader, settings: SettingsStore(), preferences: BatteryPreferences())
    }

    /// Creates the feature, reading the temperature unit from `settings` and its options from
    /// `preferences`.
    init(
        reader: any BatteryReading,
        energyReader: any EnergyReading = SystemEnergyReader(), settings: SettingsStore,
        preferences: BatteryPreferences = BatteryPreferences()
    ) {
        self.model = BatteryModel(reader: reader)
        self.energy = EnergyModel(reader: energyReader)
        self.settings = settings
        self.preferences = preferences
        self.dropdownCustomization = BatteryDropdown.customization(settings: settings, preferences: preferences)
        self.isAvailable = reader.hasBattery()
        updateEnergySampling()
        preferences.processes.onChange = { [weak self] in
            self?.energy.readAgain()
            self?.updateEnergySampling()
        }
    }

    /// The "Battery" item showing the charge; none on a Mac without a battery.
    public var menuBarItems: [MenuBarItem] {
        guard isAvailable else { return [] }
        let item = MenuBarItem(
            id: "battery", title: Self.displayName, caption: Self.displayName,
            summary: LocalizedStringResource("Battery charge.", bundle: .batteryFeature),
            symbolName: Self.symbolName, tint: .green, defaultEnabled: true,
            warningRule: Self.warningRule,
            formatThreshold: { Formatters.percent($0) },
            styleOverride: { [model, preferences] in Self.powerStateStyle(model, preferences) },
            reading: { [model, preferences] in Self.menuBarReading(model, shows: preferences.menuBarValue) })
        return [item]
    }

    /// When the charge is low. On battery power it can only fall, unless macOS corrects its
    /// estimate by a point: off 2 points above. Plugging in ends the warning at once.
    static let warningRule = WarningRule(
        comparison: .below, range: 0.05...0.5, step: 0.05, defaultThreshold: 0.2, defaultEnabled: true,
        margin: 0.02)

    /// The charge below which the item and the dropdown are red; nil while that is switched off.
    var lowChargeLimit: Double? {
        let id = Self.id.rawValue
        guard settings.warningEnabled(itemID: id, default: Self.warningRule.defaultEnabled) else { return nil }
        return settings.warningThreshold(itemID: id, rule: Self.warningRule)
    }

    /// Bluetooth devices, where Battery's dropdown used to list them.
    public var relatedModules: [RelatedModule] { [RelatedModule(sectionID: "devices", featureID: "bluetooth")] }

    /// The menu bar reading for `model`: the charge, its history and the battery glyph. The
    /// charge is the warning value only on battery power, so a low charge never turns red
    /// while plugged in.
    ///
    /// Showing the time remaining changes only the value text, and only while there is an
    /// estimate; the text's width is reserved for both, so switching between them never
    /// moves the other items.
    static func menuBarReading(_ model: BatteryModel, shows value: BatteryMenuBarValue = .charge) -> MenuBarReading {
        let snapshot = model.displayedSnapshot
        let charge = snapshot?.charge
        let glyph = snapshot.map(menuBarGlyph)
        let minutes = value == .timeRemaining ? snapshot?.minutesRemaining : nil
        var reserved = [Formatters.percent(1)]
        if value == .timeRemaining { reserved.append(BatteryText.widestClock) }
        return MenuBarReading(
            valueText: minutes.map { BatteryText.clock(minutes: $0) } ?? charge.map { Formatters.percent($0) },
            fraction: charge, history: model.history.elements, historyRange: 0...1,
            warningValue: snapshot?.isOnACPower == false ? charge : nil, warningApplies: snapshot?.isOnACPower != true,
            symbolName: glyph?.symbolName, symbolOverlay: nil, spokenStatus: glyph?.spokenStatus,
            spokenValue: minutes.map { BatteryText.spokenTime(minutes: $0, isCharging: snapshot?.state == .charging) },
            reservedValueTexts: reserved)
    }

    /// The glyph for `snapshot`.
    private static func menuBarGlyph(_ snapshot: BatterySnapshot) -> BatteryGlyph {
        let power = power(snapshot)
        return BatteryGlyph.for(level: snapshot.charge, isOnACPower: power.isOnACPower, isCharging: power.isCharging)
    }

    /// Whether `snapshot` is on external power and charging, or what the `-battery.debugState`
    /// launch argument says in DEBUG builds.
    private static func power(_ snapshot: BatterySnapshot) -> (isOnACPower: Bool, isCharging: Bool) {
        #if DEBUG
            if let debugState = BatteryDebugState.current { return debugState.power }
        #endif
        return (snapshot.isOnACPower, snapshot.state == .charging)
    }

    /// The style chosen for the current power state, while "Different style for each power state"
    /// is on; `nil` keeps each instance's own style.
    static func powerStateStyle(_ model: BatteryModel, _ preferences: BatteryPreferences) -> MenuBarStyle? {
        guard preferences.looksPerPowerState else { return nil }
        let state = model.displayedSnapshot.map { snapshot in
            let power = power(snapshot)
            return BatteryPowerState(isOnACPower: power.isOnACPower, isCharging: power.isCharging)
        }
        return BatteryPowerState.style(for: state, isOn: true, styles: preferences.styles)
    }

    /// The popover detail view.
    public var detailView: AnyView {
        AnyView(
            BatteryDetailView(
                model: model, energy: energy,
                temperatureUnit: { [settings] in settings.temperatureUnit },
                lowChargeLimit: { [weak self] in self?.lowChargeLimit }, customization: dropdownCustomization))
    }

    /// The Charge chart, then the signed Power chart.
    public var historyCharts: [HistoryChartSpec] {
        let label = LocalizedStringResource("Power", bundle: .batteryFeature)
        let power = HistoryLine(seriesKey: "battery.power", label: label, color: GaugeColor.batteryPower)
        return [
            BatteryDropdown.chargeChart,
            HistoryChartSpec(
                id: "battery.power", title: label, layout: .lines([power]), scale: .signedPeak(floor: 10),
                format: { BatteryText.signedPower($0) }),
        ]
    }

    /// The latest sample's values, once each, while the feature runs and its data is current.
    public func historyValues() -> [HistoryValue] {
        guard subscription != nil, model.status == .ok, let snapshot = model.snapshot,
            historyFreshness.isFresh(model.sampleStamp)
        else { return [] }
        return Self.historyValues(snapshot)
    }

    /// `battery.charge`, and `battery.power` (signed: + charging, − discharging) when known.
    static func historyValues(_ snapshot: BatterySnapshot) -> [HistoryValue] {
        let power = snapshot.batteryWatts.map { [HistoryValue("battery.power", $0)] } ?? []
        return ([HistoryValue("battery.charge", snapshot.charge)] + power).filter { $0.value.isFinite }
    }

    /// Nil: the options are in ``settingsSections(in:)`` and ``settingsRows(in:)``.
    public var settingsView: AnyView? { nil }

    /// On Options, a style for each power state.
    public func settingsSections(in tab: SettingsTab) -> AnyView? {
        guard tab == .options else { return nil }
        return AnyView(BatteryStyleSettings(preferences: preferences, settings: settings))
    }

    /// Under the item, what the menu bar shows; in the dropdown's contents, the energy list's
    /// options.
    public func settingsRows(in group: SettingsRowGroup) -> AnyView? {
        switch group {
        case .dropdownContents:
            AnyView(
                ProcessOptionsRows(
                    preferences.processes,
                    title: LocalizedStringResource("Energy use", bundle: .batteryFeature)))
        case .itemOptions(Self.id.rawValue): AnyView(BatteryItemRows(preferences: preferences))
        case .itemOptions, .shortcut: nil
        }
    }

    /// "Open Battery Settings".
    public var menuItems: [DropdownMenuItem] {
        let openSettings = DropdownMenuItem(
            id: "batterySettings",
            title: LocalizedStringResource("Open Battery Settings", bundle: .batteryFeature), symbolName: "bolt"
        ) {
            if !NSWorkspace.shared.open(Self.batterySettingsURL) {
                Self.logger.error("Couldn't open Battery Settings")
            }
        }
        return [openSettings]
    }

    /// Samples on every tick of `sampler`, and once right away.
    /// Calling it again replaces the previous subscription.
    public func start(sampler: Sampler) {
        subscription = sampler.subscribe { [weak self] in
            await self?.sample()
            await self?.sampleEnergy()
        }
        sampleNow()
        refreshMaximumCapacity()
    }

    /// Reads macOS's maximum capacity if the last one is old, apart from the samples, which
    /// never wait for it.
    private func refreshMaximumCapacity() {
        guard isAvailable else { return }
        Task { [model] in await model.refreshMaximumCapacity() }
    }

    /// Reads the battery.
    private func sample() async {
        await model.sample()
    }

    /// Stops sampling.
    public func stop() {
        subscription?.cancel()
        subscription = nil
    }

    /// Samples right away so the dropdown opens with fresh values.
    public func detailDidOpen() {
        openDetails.open()
        updateEnergySampling()
        sampleNow()
        refreshMaximumCapacity()
    }

    /// Reads the apps using energy once for the picture in Settings.
    public func previewDidOpen() {
        openPreviews.open()
        energy.readAgain(keepingList: false)
        updateEnergySampling()
        sampleNow()
        refreshMaximumCapacity()
    }

    public func previewDidClose() {
        guard openPreviews.close() else { return }
        updateEnergySampling()
    }

    /// Samples at once and asks for the maximum capacity, which the summary shows, but not for the apps
    /// using energy: it has no list of them.
    public func summaryDidOpen() {
        sampleNow()
        refreshMaximumCapacity()
    }

    /// Nothing went on for it.
    public func summaryDidClose() {}

    /// Stops refreshing the apps using the most energy, listed only while the dropdown is open.
    public func detailDidClose() {
        guard openDetails.close() else { return }
        updateEnergySampling()
    }

    /// Takes a sample now instead of waiting up to one interval for the next tick.
    private func sampleNow() {
        Task { [weak self] in await self?.sample() }
    }
}
