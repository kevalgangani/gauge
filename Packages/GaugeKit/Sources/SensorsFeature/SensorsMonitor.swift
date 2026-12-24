import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// Temperatures and fan speeds: the Temperature item (the hottest CPU, GPU or SoC sensor)
/// and the Fans item (the fastest fan). Both open one dropdown, fed by one reader and one
/// sampling loop.
public final class SensorsMonitor: Feature {
    /// Stable identifier, `"sensors"`.
    public static let id: FeatureID = "sensors"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("Sensors", bundle: .sensorsFeature)
    /// SF Symbol shown in Settings.
    public static let symbolName = "gauge.temperature"
    /// Colour of its tile in Settings.
    public static let tint = Color.orange
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource(
        "Temperatures, fan speeds and when they turn red.", bundle: .sensorsFeature)

    /// The Temperature item's id.
    static let temperatureItemID = "temperature"
    /// The Fans item's id.
    static let fansItemID = "fans"

    /// The temperatures the Temperature item's meters and graph span, in °C.
    static let temperatureRange: ClosedRange<Double> = 20...105
    /// Turns the Temperature item red at 95 °C by default; adjustable from 60 to 105 °C. The
    /// hottest of many sensors moves by a degree or two from one reading to the next, so the
    /// warning ends 3 °C below the limit.
    static let temperatureWarningRule = WarningRule(
        comparison: .above, range: 60...105, step: 1, defaultThreshold: 95, defaultEnabled: true, margin: 3)
    /// The lowest top of a fan graph's scale, in rpm, in the dropdown and in history.
    static let fanScaleFloor: Double = 1_000
    /// Turns the Fans item red when the fastest fan passes a share of its range; off by default.
    /// A fan holding its speed still varies a little, so the warning ends 5 points below the limit.
    static let fansWarningRule = WarningRule(
        comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: false,
        margin: 0.05)

    /// The feature's observable state.
    let model: SensorsModel
    /// The dropdown's options, shared by the detail and settings views.
    let preferences: SensorsPreferences
    /// The dropdown's sections, colours and apps row.
    public let dropdownCustomization: DropdownCustomization?
    private let reader: any SensorReading
    private let temperatureUnit: @Sendable () -> TemperatureUnit
    /// What this Mac can report, asked of the reader once.
    private let parts: KnownSensorParts
    private var subscription: SamplerSubscription?
    /// Lets history take each sample once.
    private var historyFreshness = HistoryFreshness()
    /// The open dropdowns, one per item; the full read runs while there is one.
    private var openDetails = DetailOpenCount()

    /// Creates the feature. Pass a custom `reader` only in tests or previews.
    public convenience init(reader: any SensorReading = SystemSensorReader()) {
        self.init(reader: reader, preferences: SensorsPreferences())
    }

    /// Creates the feature with its options read from `preferences` and the display unit
    /// read from `temperatureUnit`, which is called again every time the items are built.
    init(
        reader: any SensorReading, preferences: SensorsPreferences,
        temperatureUnit: @escaping @Sendable () -> TemperatureUnit = { SettingsStore.currentTemperatureUnit() },
        settings: SettingsStore = SettingsStore()
    ) {
        let parts = KnownSensorParts(reader: reader)
        self.parts = parts
        self.dropdownCustomization = SensorsDropdown.customization(settings: settings) { parts.inventory }
        self.reader = reader
        self.model = SensorsModel(reader: reader)
        self.preferences = preferences
        self.temperatureUnit = temperatureUnit
    }

    private var inventory: SensorInventory { parts.inventory }

    /// Available when the Mac has a temperature source or a fan.
    public var isAvailable: Bool { inventory.hasTemperatures || inventory.fanCount > 0 }

    /// The Temperature item, plus the Fans item on Macs with fans. Its value and threshold
    /// labels read the temperature unit each time, so a °C/°F change shows at once.
    public var menuBarItems: [MenuBarItem] {
        [temperatureItem] + (inventory.fanCount > 0 ? [fansItem] : [])
    }

    private var temperatureItem: MenuBarItem {
        MenuBarItem(
            id: Self.temperatureItemID, title: Self.resource("Temperature"), caption: Self.resource("Temp"),
            summary: Self.resource("The hottest CPU, GPU or SoC sensor."), symbolName: "gauge.temperature",
            tint: .orange, defaultEnabled: true,
            warningRule: Self.temperatureWarningRule,
            formatThreshold: { [temperatureUnit] in Formatters.temperature(celsius: $0, unit: temperatureUnit()) },
            reading: { [model, temperatureUnit] in Self.temperatureReading(model, unit: temperatureUnit()) })
    }

    private var fansItem: MenuBarItem {
        MenuBarItem(
            id: Self.fansItemID, title: Self.resource("Fans"), caption: Self.resource("Fans"),
            summary: Self.resource("The speed of the fastest fan."), symbolName: "gauge.fans", tint: Self.tint,
            defaultEnabled: false,
            warningRule: Self.fansWarningRule, formatThreshold: { Formatters.percent($0) },
            reading: { [model] in Self.fansReading(model) })
    }

    /// Where `celsius` sits in ``temperatureRange``, clamped to 0...1.
    static func temperatureFraction(celsius: Double) -> Double {
        let span = temperatureRange.upperBound - temperatureRange.lowerBound
        return min(max((celsius - temperatureRange.lowerBound) / span, 0), 1)
    }

    /// The Temperature item's reading: the hottest sensor in `unit`, with °C as the warning value.
    static func temperatureReading(_ model: SensorsModel, unit: TemperatureUnit) -> MenuBarReading {
        let celsius = model.displayedHottest?.celsius
        return MenuBarReading(
            valueText: celsius.map { Formatters.temperature(celsius: $0, unit: unit) },
            fraction: celsius.map(temperatureFraction), history: model.history.elements,
            historyRange: temperatureRange, warningValue: celsius,
            reservedValueTexts: [Formatters.temperature(celsius: 100, unit: unit)])
    }

    /// The Fans item's reading: the fastest fan's speed, with its share of its range as
    /// the meter fraction and warning value.
    static func fansReading(_ model: SensorsModel) -> MenuBarReading {
        let fan = model.displayedFastestFan
        let fraction = fan.flatMap(fanFraction)
        return MenuBarReading(
            valueText: fan.map { SensorFormat.rpm($0.rpm) }, fraction: fraction, history: model.fanHistory.elements,
            historyRange: fanGraphRange(model.fans), warningValue: fraction,
            reservedValueTexts: [SensorFormat.rpm(8888)])
    }

    /// The speeds the menu bar's fan graph spans: from 0 to the highest maximum speed of any
    /// fan, so it shows each speed as a share of what the fans can do.
    static func fanGraphRange(_ fans: [FanReading]) -> ClosedRange<Double> {
        0...(fans.map(\.maximumRPM).filter { $0.isFinite && $0 > 0 }.max() ?? 1)
    }

    /// The one dropdown both items open. It reads the temperature unit on every render.
    public var detailView: AnyView {
        AnyView(
            SensorsDetailView(
                model: model, preferences: preferences, temperatureUnit: temperatureUnit, inventory: inventory,
                customization: dropdownCustomization))
    }

    /// The Temperature chart on Macs with temperature sensors, then the Fans chart on Macs with fans.
    public var historyCharts: [HistoryChartSpec] {
        let temperature = SensorsDropdown.temperatureChart(
            sensors: model.sensors, hidden: preferences.hiddenGroups, unit: temperatureUnit)
        let fans =
            inventory.fanCount > 0 ? [SensorsDropdown.fansChart(count: inventory.fanCount, fans: model.fans)] : []
        return (inventory.hasTemperatures ? [temperature] : []) + fans
    }

    /// The latest sample's values, once each, while the feature runs and its data is current.
    public func historyValues() -> [HistoryValue] {
        guard subscription != nil, model.status == .ok, historyFreshness.isFresh(model.sampleStamp) else { return [] }
        return Self.historyValues(
            hottest: model.hottest, sensors: model.sensors, fans: model.fans, hidden: preferences.hiddenGroups)
    }

    /// `temperature.hottest`, `temperature.<category>` for each shown CPU, GPU or SoC group,
    /// and `fans.<index>` for every fan. Only these categories are recorded, because the
    /// closed-dropdown read (`includeAll: false`) always provides them; non-finite readings
    /// are left out.
    static func historyValues(
        hottest: Sensor?, sensors: [Sensor], fans: [FanReading], hidden: Set<SensorCategory>
    ) -> [HistoryValue] {
        let hottestValue = hottest.map { [HistoryValue(SensorsSeries.hottest, $0.celsius)] } ?? []
        let groupValues = SensorsSeries.groups(sensors, hidden: hidden).map {
            HistoryValue(SensorsSeries.temperature($0.category), $0.averageCelsius)
        }
        let fanValues = fans.map { HistoryValue(SensorsSeries.fan($0.index), $0.rpm) }
        return (hottestValue + groupValues + fanValues).filter { $0.value.isFinite }
    }

    /// The groups to show are rows of the Dropdown tab's Contents.
    public func settingsRows(in group: SettingsRowGroup) -> AnyView? {
        guard group == .dropdownContents else { return nil }
        return AnyView(SensorsSettingsRows(preferences: preferences))
    }

    /// No view of its own.
    public var settingsView: AnyView? { nil }

    /// Samples on every tick of `sampler`, starting right away. Calling it again replaces
    /// the previous subscription.
    public func start(sampler: Sampler) {
        subscription = sampler.subscribe { [weak model] in
            await model?.sample()
        }
        sampleNow()
    }

    /// Stops sampling.
    public func stop() {
        subscription?.cancel()
        subscription = nil
    }

    /// Reads every sensor while a dropdown is open, starting with a sample right away.
    /// Opens are counted, because the Temperature and Fans items each have one.
    public func detailDidOpen() {
        openDetails.open()
        model.includeAll = true
        sampleNow()
    }

    /// Samples at once without reading every sensor: the overview needs no more than the menu bar.
    public func summaryDidOpen() { sampleNow() }

    /// Nothing went on for it.
    public func summaryDidClose() {}

    /// Goes back to reading only the sensors the menu bar needs once no dropdown is open.
    public func detailDidClose() {
        guard openDetails.close() else { return }
        model.includeAll = false
    }

    /// Takes a sample now instead of waiting up to one interval for the next tick.
    private func sampleNow() {
        Task { [model] in await model.sample() }
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .sensorsFeature)
    }
}

/// What this Mac can report: which sensors it has never changes, so the reader is asked once, when somebody
/// first wants to know.
@MainActor
private final class KnownSensorParts {
    private let reader: any SensorReading
    private(set) lazy var inventory = reader.inventory()

    init(reader: any SensorReading) { self.reader = reader }
}
