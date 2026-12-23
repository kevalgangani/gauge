import GaugeCore
import GaugeUI
import SwiftUI

/// The ring of the hottest sensor, beside its name, the fastest fan and the GPU's average.
struct SensorsOverview: View {
    let model: SensorsModel
    let preferences: SensorsPreferences
    let unit: TemperatureUnit
    let inventory: SensorInventory
    /// Whether the fan's row says which fan it is, for who hid the Fans section.
    let namesFastestFan: Bool
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        OverviewSection(
            rows: Self.rows(
                model: model, preferences: preferences, unit: unit, fanCount: inventory.fanCount,
                namesFastestFan: namesFastestFan)
        ) {
            ring
        }
    }

    private var ring: some View {
        let celsius = model.displayedHottest?.celsius
        let color = palette.color(SensorsDropdown.temperature)
        // The range of the item's ring in the menu bar, so the two agree.
        let parts = celsius.map { [RingPart(fraction: SensorsMonitor.temperatureFraction(celsius: $0), color: color)] }
        return RingView(
            parts: parts ?? [],
            valueText: model.loadState.text(celsius.map { SensorFormat.degrees(celsius: $0, unit: unit) }),
            label: LocalizedStringResource("Hottest temperature", bundle: .sensorsFeature),
            isAvailable: model.loadState != .unavailable)
    }

    /// The hottest sensor, the fastest fan on a Mac with fans, and the GPU's average where there
    /// are GPU sensors the user shows.
    static func rows(
        model: SensorsModel, preferences: SensorsPreferences, unit: TemperatureUnit, fanCount: Int,
        namesFastestFan: Bool
    ) -> [OverviewRow] {
        let hottest = OverviewRow(
            id: "hottest", symbolName: SensorsMonitor.symbolName,
            value: model.loadState.text(model.displayedHottest?.label),
            label: LocalizedStringResource("Hottest sensor", bundle: .sensorsFeature))
        let fan = fanCount > 0 ? [fanRow(model, names: namesFastestFan)] : []
        return [hottest] + fan + gpuRow(model, preferences: preferences, unit: unit)
    }

    private static func fanRow(_ model: SensorsModel, names: Bool) -> OverviewRow {
        let fan = model.displayedFastestFan
        let named = fan.flatMap { fan in
            names ? String(localized: SensorsDropdown.fanLabel(fan.index)) : nil
        }
        return OverviewRow(
            id: "fan", symbolName: "gauge.fans",
            value: model.loadState.text(fan.map { SensorFormat.rpm($0.rpm) }),
            label: named.map { LocalizedStringResource("\($0), fastest", bundle: .sensorsFeature) }
                ?? LocalizedStringResource("Fastest fan", bundle: .sensorsFeature))
    }

    private static func gpuRow(
        _ model: SensorsModel, preferences: SensorsPreferences, unit: TemperatureUnit
    ) -> [OverviewRow] {
        let group = sensorGroups(model.sensors, hidden: []).first { $0.category == .gpu }
        // Once there are readings it is known whether this Mac has GPU sensors.
        let isMissing = model.loadState == .ready && group == nil
        guard !preferences.hiddenGroups.contains(.gpu), !isMissing else { return [] }
        let average = group.map { Formatters.temperature(celsius: $0.averageCelsius, unit: unit) }
        let row = OverviewRow(
            id: "gpu", symbolName: "gauge.gpu",
            value: model.loadState.text(model.loadState == .unavailable ? nil : average),
            label: LocalizedStringResource("GPU average", bundle: .sensorsFeature))
        return [row]
    }
}
