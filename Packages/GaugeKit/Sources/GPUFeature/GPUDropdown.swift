import GaugeCore
import GaugeUI
import SwiftUI

/// What the Dropdown tab of the GPU's Settings page can change: the sections, in the order they
/// have until the user moves them, and the colours.
///
/// The ids are saved in settings and never change.
enum GPUDropdown {
    /// The utilisation over time.
    static let graph = DropdownSection(
        id: "graph", title: LocalizedStringResource("Usage history", bundle: .gpuFeature), isInCombined: true)
    /// What else the GPU reports. Hidden until switched on, as the overview shows the same so far.
    static let details = DropdownSection(
        id: "details", title: LocalizedStringResource("Details", bundle: .gpuFeature), isShownByDefault: false)

    /// The sections, top to bottom.
    static let sections = [DropdownSection.overview, graph, details, .apps]

    /// The ids of the sections with something to show.
    static func present(hasDetails: Bool) -> Set<String> {
        let always: Set = [DropdownSection.overview.id, graph.id]
        return hasDetails ? always.union([details.id]) : always
    }

    /// The utilisation, in the ring and the graph.
    static let usage = DropdownColorWell(
        id: "gpu", title: LocalizedStringResource("Usage", bundle: .gpuFeature), defaultColor: GaugeColor.gpu)

    /// Every colour that can be changed.
    static let colorWells = [usage, .sectionTitles]

    /// The user's choices, read from `settings`, with Activity Monitor in the apps row.
    @MainActor static func customization(settings: SettingsStore, model: GPUModel) -> DropdownCustomization {
        DropdownCustomization(
            featureID: GPUMonitor.id, sections: sections, colorWells: colorWells,
            defaultApps: [DropdownMenuItem.activityMonitorBundleID], settings: settings,
            present: { present(hasDetails: !model.reportedStages.isEmpty) })
    }
}
