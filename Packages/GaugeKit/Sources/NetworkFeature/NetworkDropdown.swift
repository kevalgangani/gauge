import GaugeCore
import GaugeUI
import SwiftUI

/// What Edit Dropdown can change in the Network dropdown: its sections, in today's order,
/// and the colours of its traffic graph.
enum NetworkDropdown {
    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection(id: "traffic", title: resource("Graph")),
        DropdownSection(id: "interfaces", title: resource("Interfaces")),
        DropdownSection(id: "addresses", title: resource("Addresses")),
        DropdownSection(id: "publicAddress", title: resource("Public Address")),
        DropdownSection(id: "processes", title: resource("Processes")),
        DropdownSection(id: "session", title: resource("This Session")),
        DropdownSection.apps,
    ]

    /// Download in the graph.
    static let download = DropdownColorWell(
        id: "download", title: resource("Download"), defaultColor: GaugeColor.download)
    /// Upload in the graph.
    static let upload = DropdownColorWell(id: "upload", title: resource("Upload"), defaultColor: GaugeColor.upload)

    /// Every colour Edit Dropdown offers.
    static let colorWells = [download, upload, .sectionTitles]

    /// The Network dropdown's customization, read from `settings`, with an empty apps row.
    @MainActor static func customization(settings: SettingsStore = SettingsStore()) -> DropdownCustomization {
        DropdownCustomization(
            featureID: NetworkMonitor.id, sections: sections, colorWells: colorWells, defaultApps: [],
            settings: settings,
            // Read once the module's redesign is in; it says then which are there.
            present: { Set(sections.map(\.id)) })
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .networkFeature)
    }
}
