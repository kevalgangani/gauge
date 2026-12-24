import GaugeCore
import GaugeUI
import SwiftUI

/// The Sensors dropdown: the hottest sensor's ring, both histories, the fans and the temperatures.
struct SensorsDetailView: View {
    let model: SensorsModel
    let preferences: SensorsPreferences
    /// Returns the unit the user chose. Called on every render, because the app builds the popover
    /// once per status item, so a °C/°F change shows with the next sample.
    let temperatureUnit: @Sendable () -> TemperatureUnit
    /// What this Mac can report.
    let inventory: SensorInventory
    /// The user's section order, colours and apps row; nil for the defaults and no apps.
    let customization: DropdownCustomization?
    /// In Combined, where the only part below the overview is an open block's temperature graph.
    @Environment(\.isDropdownSummary) private var isSummary

    private var present: Set<String> {
        SensorsDropdown.present(hasTemperatures: inventory.hasTemperatures, fanCount: inventory.fanCount)
    }

    var body: some View {
        let unit = temperatureUnit()
        SectionedDropdown(customization: customization, sections: SensorsDropdown.sections, present: present) {
            header(unit: unit)
        } section: { id in
            section(id, unit: unit)
        }
    }

    /// The hottest temperature beside the module's name in Combined; the fastest fan on a Mac that
    /// only has fans.
    private func header(unit: TemperatureUnit) -> DropdownHeader {
        let value =
            inventory.hasTemperatures
            ? model.displayedHottest.map { Formatters.temperature(celsius: $0.celsius, unit: unit) }
            : model.displayedFastestFan.map { SensorFormat.rpm($0.rpm) }
        return DropdownHeader(
            title: SensorsMonitor.displayName, context: nil, value: value, unit: nil,
            isLoading: model.loadState == .loading)
    }

    /// Whether the Fans section is on screen, so the overview needn't say which fan is fastest.
    private var showsFans: Bool { customization?.visibleSectionIDs.contains(SensorsDropdown.fansID) ?? true }

    @ViewBuilder private func section(_ id: String, unit: TemperatureUnit) -> some View {
        switch id {
        case DropdownSection.overview.id:
            SensorsOverview(
                model: model, preferences: preferences, unit: unit, inventory: inventory,
                namesFastestFan: !showsFans && inventory.fanCount > 1)
        case SensorsDropdown.historyID: temperatureHistory(unit: unit)
        case SensorsDropdown.fanHistoryID: fanHistory
        case SensorsDropdown.fansID: SensorFans(model: model, fanCount: inventory.fanCount)
        case SensorsDropdown.temperaturesID:
            SensorTemperatures(
                // After repeated failures the last readings are not current ones.
                sensors: model.status == .unavailable ? [] : model.sensors, hidden: preferences.hiddenGroups,
                unit: unit, loadState: model.loadState)
        default: EmptyView()
        }
    }

    private func temperatureHistory(unit: TemperatureUnit) -> some View {
        let chart = SensorsDropdown.temperatureChart(
            // A block of Combined has no legend, so only the line of the ring above the graph.
            sensors: isSummary ? [] : model.sensors, hidden: preferences.hiddenGroups,
            unit: { [temperatureUnit] in temperatureUnit() })
        return HistorySection(
            title: LocalizedStringResource("Temperature history", bundle: .sensorsFeature),
            graph: .recorded(chart, SensorsDropdown.temperatureLines(chart, model: model, unit: unit)),
            label: LocalizedStringResource("Temperature history", bundle: .sensorsFeature),
            isAvailable: model.loadState != .unavailable)
    }

    private var fanHistory: some View {
        let chart = SensorsDropdown.fansChart(count: inventory.fanCount, fans: model.fans)
        return HistorySection(
            title: LocalizedStringResource("Fan history", bundle: .sensorsFeature),
            graph: .recorded(chart, SensorsDropdown.fanLines(chart, model: model)),
            label: LocalizedStringResource("Fan history", bundle: .sensorsFeature),
            isAvailable: model.loadState != .unavailable)
    }
}
