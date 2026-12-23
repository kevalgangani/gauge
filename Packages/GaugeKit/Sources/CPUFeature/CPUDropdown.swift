import GaugeCore
import GaugeUI
import SwiftUI

/// What Edit Dropdown can change in the CPU dropdown: its sections, in today's order, and
/// the colours of its graphs.
enum CPUDropdown {
    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection(id: "graph", title: resource("Graph")),
        DropdownSection(id: "gpu", title: resource("GPU")),
        DropdownSection(id: "loadAverage", title: resource("Load Average")),
        DropdownSection(id: "cores", title: resource("Cores")),
        DropdownSection(id: "processes", title: resource("Top Processes")),
        DropdownSection.apps,
    ]

    /// User load in the graph.
    static let user = DropdownColorWell(id: "user", title: resource("User"), defaultColor: GaugeColor.userLoad)
    /// System load in the graph.
    static let system = DropdownColorWell(
        id: "system", title: resource("System"), defaultColor: GaugeColor.systemLoad)
    /// The 1, 5 and 15 minute load averages, in that order.
    static let loadAverages = [
        DropdownColorWell(id: "load1", title: resource("1 min"), defaultColor: GaugeColor.loadAverages[0]),
        DropdownColorWell(id: "load5", title: resource("5 min"), defaultColor: GaugeColor.loadAverages[1]),
        DropdownColorWell(id: "load15", title: resource("15 min"), defaultColor: GaugeColor.loadAverages[2]),
    ]

    /// Every colour Edit Dropdown offers.
    static let colorWells = [user, system] + loadAverages + [.sectionTitles]

    /// The CPU dropdown's customization, read from `settings`, with Activity Monitor in the apps row.
    @MainActor static func customization(settings: SettingsStore = SettingsStore()) -> DropdownCustomization {
        DropdownCustomization(
            featureID: CPUMonitor.id, sections: sections, colorWells: colorWells,
            defaultApps: [DropdownMenuItem.activityMonitorBundleID], settings: settings)
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .cpuFeature)
    }
}
