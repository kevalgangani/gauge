import GaugeCore
import GaugeUI
import SwiftUI

/// What Edit Dropdown can change in the Battery dropdown: its sections, in today's order,
/// and the charge graph's colour.
enum BatteryDropdown {
    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection(id: "graph", title: resource("Graph")),
        DropdownSection(id: "health", title: resource("Health")),
        DropdownSection(id: "power", title: resource("Power")),
        DropdownSection(id: energyID, title: resource("Energy Use")),
        DropdownSection(id: "devices", title: resource("Devices")),
        DropdownSection.apps,
    ]

    /// The Energy Use section's id.
    static let energyID = "energy"

    /// The charge in the graph.
    static let charge = DropdownColorWell(id: "charge", title: resource("Charge"), defaultColor: GaugeColor.battery)

    /// Every colour Edit Dropdown offers.
    static let colorWells = [charge, .sectionTitles]

    /// The Battery dropdown's customization, read from `settings`, with an empty apps row.
    @MainActor static func customization(settings: SettingsStore = SettingsStore()) -> DropdownCustomization {
        DropdownCustomization(
            featureID: BatteryMonitor.id, sections: sections, colorWells: colorWells, defaultApps: [],
            settings: settings)
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .batteryFeature)
    }
}
