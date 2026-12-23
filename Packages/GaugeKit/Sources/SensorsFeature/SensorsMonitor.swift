import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// Temperatures and fan speeds: the Temperature item (the hottest CPU, GPU or SoC sensor)
/// and the Fans item (the fastest fan). Each item opens its own dropdown, both fed by one
/// reader and one sampling loop.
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

    /// The dropdown a menu bar item opens.
    enum Dropdown: Equatable {
        /// The hottest-temperature graph and the temperatures.
        case temperature
        /// The fan-speed graph and the fans.
        case fans
    }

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
    /// The dropdowns' sections, colours and apps row, edited in Edit Dropdown.
    public let dropdownCustomization: DropdownCustomization?
    private let reader: any SensorReading
    private let temperatureUnit: @Sendable () -> TemperatureUnit
    private var cachedInventory: SensorInventory?
    private var subscription: SamplerSubscription?
    /// Lets history take each sample once.
    private var historyFreshness = HistoryFreshness()
    /// How many of the dropdowns (Temperature's and Fans') are open; the full read runs
    /// while it is above 0.
    private var openDetailCount = 0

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
        self.dropdownCustomization = SensorsDropdown.customization(settings: settings)
        self.reader = reader
        self.model = SensorsModel(reader: reader)
        self.preferences = preferences
        self.temperatureUnit = temperatureUnit
    }

    /// What this Mac can report, asked of the reader once.
    private var inventory: SensorInventory {
        if let cachedInventory { return cachedInventory }
        let inventory = reader.inventory()
        cachedInventory = inventory
        return inventory
    }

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
    /// fan, so it shows each speed as a share of what the fans can do. The dropdown's graph
    /// scales to recent speeds instead (``SensorsFansDetailView/graphRange(series:)``).
    static func fanGraphRange(_ fans: [FanReading]) -> ClosedRange<Double> {
        0...(fans.map(\.maximumRPM).filter { $0.isFinite && $0 > 0 }.max() ?? 1)
    }

    /// The dropdown the item `itemID` opens: the fans for the Fans item, the temperatures
    /// for every other id.
    static func dropdown(for itemID: String) -> Dropdown {
        itemID == fansItemID ? .fans : .temperature
    }

    /// The Temperature item's dropdown. It reads the temperature unit on every render.
    public var detailView: AnyView {
        AnyView(
            SensorsDetailView(
                model: model, preferences: preferences, temperatureUnit: temperatureUnit,
                customization: dropdownCustomization))
    }

    /// The Fans dropdown for the Fans item; the temperatures for the Temperature item.
    public func detailView(for itemID: String) -> AnyView {
        switch Self.dropdown(for: itemID) {
        case .temperature: detailView
        case .fans: AnyView(SensorsFansDetailView(model: model, customization: dropdownCustomization))
        }
    }

    /// The Temperature chart, then the Fans chart on Macs with fans.
    public var historyCharts: [HistoryChartSpec] {
        [temperatureChart] + (inventory.fanCount > 0 ? [fansChart] : [])
    }

    /// Only the chart of the item's own dropdown: Temperature for the Temperature item,
    /// Fans for the Fans item (none on a fanless Mac).
    public func historyCharts(for itemID: String) -> [HistoryChartSpec] {
        switch Self.dropdown(for: itemID) {
        case .temperature: [temperatureChart]
        case .fans: inventory.fanCount > 0 ? [fansChart] : []
        }
    }

    /// The hottest sensor and each CPU, GPU and SoC group this Mac has and the user shows,
    /// in °C, formatted in the unit chosen when the chart draws.
    private var temperatureChart: HistoryChartSpec {
        let hottest = HistoryLine(
            seriesKey: "temperature.hottest", label: Self.resource("Hottest"), color: GaugeColor.temperature)
        let groups = Self.historyGroups(model.sensors, hidden: preferences.hiddenGroups).map { group in
            HistoryLine(
                seriesKey: Self.temperatureKey(group.category), label: group.category.displayName,
                color: Self.historyColor(group.category))
        }
        return HistoryChartSpec(
            id: Self.temperatureItemID, title: Self.resource("Temperature"), layout: .lines([hottest] + groups),
            scale: .peak(floor: 50),
            format: { [temperatureUnit] in Formatters.temperature(celsius: $0, unit: temperatureUnit()) })
    }

    /// One line per fan, in rpm.
    private var fansChart: HistoryChartSpec {
        let lines = (0..<inventory.fanCount).map { index in
            HistoryLine(
                seriesKey: Self.fanKey(index),
                label: LocalizedStringResource("Fan \(index + 1)", bundle: .sensorsFeature),
                color: SensorsFansDetailView.color(index))
        }
        return HistoryChartSpec(
            id: "fans", title: Self.resource("Fans"), layout: .lines(lines),
            scale: .peak(floor: Self.fanScaleFloor), format: { SensorFormat.rpm($0) })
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
        let hottestValue = hottest.map { [HistoryValue("temperature.hottest", $0.celsius)] } ?? []
        let groupValues = historyGroups(sensors, hidden: hidden).map {
            HistoryValue(temperatureKey($0.category), $0.averageCelsius)
        }
        let fanValues = fans.map { HistoryValue(fanKey($0.index), $0.rpm) }
        return (hottestValue + groupValues + fanValues).filter { $0.value.isFinite }
    }

    /// The shown groups among the CPU, GPU and SoC categories, in display order.
    private static func historyGroups(_ sensors: [Sensor], hidden: Set<SensorCategory>) -> [SensorGroup] {
        sensorGroups(sensors, hidden: hidden).filter { SensorCategory.hottestCategories.contains($0.category) }
    }

    private static func temperatureKey(_ category: SensorCategory) -> String { "temperature.\(category.rawValue)" }

    private static func fanKey(_ index: Int) -> String { "fans.\(index)" }

    /// The history line colour of a temperature group.
    private static func historyColor(_ category: SensorCategory) -> Color {
        switch category {
        case .cpu: GaugeColor.temperatureCPU
        case .gpu: GaugeColor.temperatureGPU
        case .soc: GaugeColor.temperatureSoC
        default: GaugeColor.temperature
        }
    }

    /// The dropdown options: which temperature groups appear.
    public var settingsView: AnyView? { AnyView(SensorsSettingsView(preferences: preferences)) }

    /// The temperature groups on the Temperature item's page; the Fans dropdown has no options.
    public func settingsView(for itemID: String) -> AnyView? {
        switch Self.dropdown(for: itemID) {
        case .temperature: settingsView
        case .fans: nil
        }
    }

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
        openDetailCount += 1
        model.includeAll = true
        sampleNow()
    }

    /// Goes back to reading only the sensors the menu bar needs once no dropdown is open.
    public func detailDidClose() {
        openDetailCount = max(openDetailCount - 1, 0)
        model.includeAll = openDetailCount > 0
    }

    /// Takes a sample now instead of waiting up to one interval for the next tick.
    private func sampleNow() {
        Task { [model] in await model.sample() }
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .sensorsFeature)
    }
}
