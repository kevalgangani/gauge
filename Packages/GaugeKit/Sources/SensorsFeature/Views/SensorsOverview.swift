import GaugeCore
import GaugeUI
import SwiftUI

/// The ring of the hottest sensor, beside its name, the fastest fan and the average of the GPU or CPU.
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
            isAvailable: model.loadState != .unavailable,
            spokenValue: celsius.map { Formatters.temperature(celsius: $0, unit: unit) })
    }

    /// The hottest sensor, the fastest fan on a Mac with fans, and the average of the GPU or CPU: as
    /// many rows in every state, so the overview keeps its height.
    static func rows(
        model: SensorsModel, preferences: SensorsPreferences, unit: TemperatureUnit, fanCount: Int,
        namesFastestFan: Bool
    ) -> [OverviewRow] {
        let hottest = OverviewRow(
            id: "hottest", symbolName: SensorsMonitor.symbolName,
            value: model.loadState.text(model.displayedHottest?.label),
            label: LocalizedStringResource("Hottest sensor", bundle: .sensorsFeature))
        let fan = fanCount > 0 ? [fanRow(model, names: namesFastestFan)] : []
        return [hottest] + fan + [averageRow(model, preferences: preferences, unit: unit)]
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

    /// The GPU's average where this Mac has GPU sensors the user shows, else the CPU's.
    private static func averageRow(
        _ model: SensorsModel, preferences: SensorsPreferences, unit: TemperatureUnit
    ) -> OverviewRow {
        // The sensors last read, not only current ones, so a failed read doesn't swap the row.
        let hasGPU = model.sensors.contains { $0.category == .gpu } && !preferences.hiddenGroups.contains(.gpu)
        let category: SensorCategory = hasGPU ? .gpu : .cpu
        let group = model.displayedGroups.first { $0.category == category }
        let average = group.map { Formatters.temperature(celsius: $0.averageCelsius, unit: unit) }
        return OverviewRow(
            id: "average", symbolName: hasGPU ? "gauge.gpu" : "gauge.cpu",
            value: model.loadState.text(average),
            label: hasGPU
                ? LocalizedStringResource("GPU average", bundle: .sensorsFeature)
                : LocalizedStringResource("CPU average", bundle: .sensorsFeature))
    }
}
