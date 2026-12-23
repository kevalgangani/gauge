import GaugeCore
import GaugeUI
import SwiftUI

/// What Edit Dropdown can change in the GPU dropdown: its sections and colours.
enum GPUDropdown {
    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection(id: "overview", title: resource("Overview")),
        DropdownSection(id: "graph", title: resource("Graph")),
        DropdownSection(id: "details", title: resource("Details")),
        DropdownSection.apps,
    ]

    /// GPU utilisation.
    static let gpu = DropdownColorWell(id: "gpu", title: resource("GPU"), defaultColor: GaugeColor.gpu)

    /// Every colour Edit Dropdown offers.
    static let colorWells = [gpu, .sectionTitles]

    /// The GPU dropdown's customization, read from `settings`, with Activity Monitor in the apps row.
    @MainActor static func customization(settings: SettingsStore) -> DropdownCustomization {
        DropdownCustomization(
            featureID: GPUMonitor.id, sections: sections, colorWells: colorWells,
            defaultApps: [DropdownMenuItem.activityMonitorBundleID], settings: settings)
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .gpuFeature)
    }
}
