import GaugeCore
import GaugeUI
import SwiftUI

/// What Edit Dropdown can change in the Memory dropdown: its sections, in today's order,
/// and the colours of its graph and breakdown.
enum MemoryDropdown {
    /// The sections, top to bottom by default. The graph keeps the id "pressure", which it
    /// showed at first, so saved layouts still find it.
    static let sections = [
        DropdownSection(id: "pressure", title: resource("Graph")),
        DropdownSection(id: "breakdown", title: resource("Breakdown")),
        DropdownSection(id: "pages", title: resource("Pages")),
        DropdownSection(id: "processes", title: resource("Top Processes")),
        DropdownSection.apps,
    ]

    /// The memory used graph while pressure is normal; warning and critical keep yellow and red.
    /// Saved colours know it as "pressure".
    static let used = DropdownColorWell(
        id: "pressure", title: resource("Used"), defaultColor: GaugeColor.memoryUsed)
    /// App memory in the breakdown.
    static let app = DropdownColorWell(id: "app", title: resource("App"), defaultColor: GaugeColor.memoryApp)
    /// Wired memory in the breakdown.
    static let wired = DropdownColorWell(id: "wired", title: resource("Wired"), defaultColor: GaugeColor.memoryWired)
    /// Compressed memory in the breakdown.
    static let compressed = DropdownColorWell(
        id: "compressed", title: resource("Compressed"), defaultColor: GaugeColor.memoryCompressed)

    /// Every colour Edit Dropdown offers.
    static let colorWells = [used, app, wired, compressed, .sectionTitles]

    /// The Memory dropdown's customization, read from `settings`, with Activity Monitor in the apps row.
    @MainActor static func customization(settings: SettingsStore = SettingsStore()) -> DropdownCustomization {
        DropdownCustomization(
            featureID: MemoryMonitor.id, sections: sections, colorWells: colorWells,
            defaultApps: [MemoryMonitor.activityMonitorBundleID], settings: settings)
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .memoryFeature)
    }
}
