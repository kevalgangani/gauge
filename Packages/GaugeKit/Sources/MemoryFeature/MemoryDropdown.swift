import GaugeCore
import GaugeUI
import SwiftUI

/// What the Memory dropdown is made of: its sections, the colours of its ring, graph and breakdown,
/// and the chart of its recorded history.
enum MemoryDropdown {
    /// The graph keeps the id "pressure", which it showed at first, so saved layouts still find it.
    static let historyID = "pressure"
    static let breakdownID = "breakdown"
    static let pagesID = "pages"
    static let processesID = "processes"

    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection.overview,
        DropdownSection(id: historyID, title: resource("Usage history"), isInCombined: true),
        DropdownSection(id: breakdownID, title: resource("Breakdown")),
        DropdownSection(id: pagesID, title: resource("Pages")),
        DropdownSection(id: processesID, title: resource("Top processes"), isInCombined: true),
        DropdownSection.apps,
    ]

    /// Every Mac has all of these; the process list only when it has rows to hold.
    static func present(listsProcesses: Bool) -> Set<String> {
        Set([DropdownSection.overview.id, historyID, breakdownID, pagesID] + (listsProcesses ? [processesID] : []))
    }

    /// App memory.
    static let app = DropdownColorWell(id: "app", title: resource("App"), defaultColor: GaugeColor.memoryApp)
    /// Wired memory.
    static let wired = DropdownColorWell(id: "wired", title: resource("Wired"), defaultColor: GaugeColor.memoryWired)
    /// Compressed memory.
    static let compressed = DropdownColorWell(
        id: "compressed", title: resource("Compressed"), defaultColor: GaugeColor.memoryCompressed)

    /// Every colour Settings offers.
    static let colorWells = [app, wired, compressed, .sectionTitles]

    /// The recorded history: used memory on a fixed 0 to 100% axis.
    static var historyChart: HistoryChartSpec {
        let used = HistoryLine(seriesKey: "memory.used", label: resource("Used"), color: GaugeColor.memoryUsed)
        return HistoryChartSpec(
            id: "memory", title: resource("Memory"), layout: .lines([used]), scale: .fixed(0...1),
            format: { Formatters.percent($0) })
    }

    /// The Memory dropdown's customization, read from `settings`, with Activity Monitor in the apps row.
    @MainActor static func customization(
        settings: SettingsStore, preferences: MemoryPreferences
    ) -> DropdownCustomization {
        DropdownCustomization(
            featureID: MemoryMonitor.id, sections: sections, colorWells: colorWells,
            defaultApps: [DropdownMenuItem.activityMonitorBundleID], settings: settings,
            present: { present(listsProcesses: preferences.processes.topProcessCount > 0) })
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .memoryFeature)
    }
}
