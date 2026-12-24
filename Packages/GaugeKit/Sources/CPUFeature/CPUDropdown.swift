import GaugeCore
import GaugeUI
import SwiftUI

/// What the Dropdown tab of CPU's Settings page can change: the sections, in the order they have
/// until the user moves them, and the colours of the graphs.
///
/// The ids are saved in settings and never change.
enum CPUDropdown {
    /// The system's and the user's share of the load over time.
    static let graph = DropdownSection(
        id: "graph", title: LocalizedStringResource("Usage history", bundle: .cpuFeature), isInCombined: true)
    /// The line that leads to the GPU's dropdown. Until 1.7.0 the GPU itself was here.
    static let gpu = DropdownSection(id: "gpu", title: LocalizedStringResource("GPU", bundle: .cpuFeature))
    /// A bar for each core.
    static let cores = DropdownSection(id: "cores", title: LocalizedStringResource("Cores", bundle: .cpuFeature))
    /// The load averages over time.
    static let loadAverage = DropdownSection(
        id: "loadAverage", title: LocalizedStringResource("Load average", bundle: .cpuFeature))
    /// The busiest apps or processes.
    static let processes = DropdownSection(
        id: "processes", title: LocalizedStringResource("Top processes", bundle: .cpuFeature), isInCombined: true)

    /// The sections, top to bottom.
    static let sections = [DropdownSection.overview, graph, gpu, cores, loadAverage, processes, .apps]

    /// The ids of the sections with something to show.
    static func present(listsProcesses: Bool) -> Set<String> {
        var ids: Set = [DropdownSection.overview.id, graph.id, gpu.id, cores.id, loadAverage.id]
        if listsProcesses { ids.insert(processes.id) }
        return ids
    }

    /// The module ``gpu`` is about.
    static let gpuModule = RelatedModule(sectionID: gpu.id, featureID: "gpu")

    /// The system's share in the graph.
    static let system = DropdownColorWell(
        id: "system", title: LocalizedStringResource("System", bundle: .cpuFeature),
        defaultColor: GaugeColor.systemLoad)
    /// The user's share in the graph, and the total where only that is recorded.
    static let user = DropdownColorWell(
        id: "user", title: LocalizedStringResource("User", bundle: .cpuFeature), defaultColor: GaugeColor.userLoad)
    /// The 1, 5 and 15 minute load averages, in that order.
    static let loadAverages = [
        DropdownColorWell(
            id: "load1", title: LocalizedStringResource("1 min", bundle: .cpuFeature),
            defaultColor: GaugeColor.loadAverages[0]),
        DropdownColorWell(
            id: "load5", title: LocalizedStringResource("5 min", bundle: .cpuFeature),
            defaultColor: GaugeColor.loadAverages[1]),
        DropdownColorWell(
            id: "load15", title: LocalizedStringResource("15 min", bundle: .cpuFeature),
            defaultColor: GaugeColor.loadAverages[2]),
    ]

    /// Every colour that can be changed.
    static let colorWells = [system, user] + loadAverages + [.sectionTitles]

    /// The user's choices, read from `settings`, with Activity Monitor in the apps row.
    @MainActor static func customization(
        settings: SettingsStore, preferences: CPUPreferences
    ) -> DropdownCustomization {
        DropdownCustomization(
            featureID: CPUMonitor.id, sections: sections, colorWells: colorWells,
            defaultApps: [DropdownMenuItem.activityMonitorBundleID], settings: settings,
            present: { present(listsProcesses: preferences.processes.topProcessCount > 0) })
    }
}
