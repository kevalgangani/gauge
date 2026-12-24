import GaugeCore
import GaugeUI
import SwiftUI

/// What Settings can change in the Battery dropdown: its sections, in today's order,
/// and the charge graph's colour.
enum BatteryDropdown {
    /// The graph's section id.
    static let historyID = "graph"
    static let healthID = "health"
    static let powerID = "power"
    static let energyID = "energy"
    /// The line that leads to Bluetooth, where the dropdown used to list its devices.
    static let devicesID = "devices"
    static let bluetoothID: FeatureID = "bluetooth"

    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection.overview,
        DropdownSection(id: historyID, title: resource("Charge history"), isInCombined: true),
        DropdownSection(id: healthID, title: resource("Health")),
        DropdownSection(id: powerID, title: resource("Power")),
        DropdownSection(id: energyID, title: resource("Energy use"), isInCombined: true),
        DropdownSection(id: devicesID, title: resource("Devices")),
        DropdownSection.apps,
    ]

    /// The charge in the battery picture, its capacity bar and the graph.
    static let charge = DropdownColorWell(id: "charge", title: resource("Charge"), defaultColor: GaugeColor.battery)

    /// Every colour Settings offers.
    static let colorWells = [charge, .sectionTitles]

    /// The recorded charge: its series, and the chart that shows it.
    static let chargeSeriesKey = "battery.charge"
    /// The same for the power going into the battery or out of it.
    static let powerSeriesKey = "battery.power"

    /// The recorded charge, drawn in the dropdown and in the history window.
    static var chargeChart: HistoryChartSpec {
        let line = HistoryLine(
            seriesKey: chargeSeriesKey, label: resource("Charge"), color: GaugeColor.battery, wellID: charge.id)
        return HistoryChartSpec(
            id: chargeSeriesKey, title: resource("Charge"), layout: .lines([line]), scale: .fixed(0...1),
            format: { Formatters.percent($0) })
    }

    /// A Mac with a battery has all of these; the energy list only when it has rows to hold.
    static func present(listsEnergy: Bool) -> Set<String> {
        Set([DropdownSection.overview.id, historyID, healthID, powerID, devicesID] + (listsEnergy ? [energyID] : []))
    }

    /// The Battery dropdown's customization, read from `settings`, with an empty apps row.
    @MainActor static func customization(
        settings: SettingsStore, preferences: BatteryPreferences
    ) -> DropdownCustomization {
        DropdownCustomization(
            featureID: BatteryMonitor.id, sections: sections, colorWells: colorWells, defaultApps: [],
            settings: settings,
            present: { present(listsEnergy: preferences.processes.topProcessCount > 0) })
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .batteryFeature)
    }
}
