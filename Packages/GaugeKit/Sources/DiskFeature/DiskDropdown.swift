import GaugeCore
import GaugeUI
import SwiftUI

/// What Edit Dropdown can change in the Disk dropdown: its sections, in today's order, and
/// the colours of its activity graph and capacity bars.
///
/// Network Disks, Removable and Not Mounted keep their shown flags under the keys of the
/// Options toggles that came first (`disk.showNetwork`, `disk.showRemovable`,
/// `disk.showNotMounted`), so the toggles and Edit Dropdown are one setting.
enum DiskDropdown {
    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection(id: "activity", title: resource("Activity")),
        DropdownSection(id: "volumes", title: resource("Disks")),
        DropdownSection(id: networkID, title: resource("Network Disks"), visibilityKey: "disk.showNetwork"),
        DropdownSection(id: removableID, title: resource("Removable"), visibilityKey: "disk.showRemovable"),
        DropdownSection(
            id: notMountedID, title: resource("Not Mounted"), isShownByDefault: false,
            visibilityKey: "disk.showNotMounted"),
        DropdownSection.apps,
    ]

    /// The Network Disks section's id.
    static let networkID = "networkDisks"
    /// The Removable section's id.
    static let removableID = "removable"
    /// The Not Mounted section's id.
    static let notMountedID = "notMounted"

    /// Reads in the activity graph.
    static let read = DropdownColorWell(id: "read", title: resource("Read"), defaultColor: GaugeColor.diskRead)
    /// Writes in the activity graph.
    static let write = DropdownColorWell(id: "write", title: resource("Write"), defaultColor: GaugeColor.diskWrite)
    /// The used part of each volume's bar.
    static let used = DropdownColorWell(id: "used", title: resource("Used"), defaultColor: GaugeColor.capacity)

    /// Every colour Edit Dropdown offers.
    static let colorWells = [read, write, used, .sectionTitles]

    /// The Disk dropdown's customization, read from `settings`, with Disk Utility in the apps row.
    @MainActor static func customization(settings: SettingsStore = SettingsStore()) -> DropdownCustomization {
        DropdownCustomization(
            featureID: DiskMonitor.id, sections: sections, colorWells: colorWells,
            defaultApps: [DiskMonitor.diskUtilityBundleID], settings: settings,
            // Read once the module's redesign is in; it says then which are there.
            present: { Set(sections.map(\.id)) })
    }

    /// Which optional volume sections `customization` shows.
    @MainActor static func sectionOptions(_ customization: DropdownCustomization) -> DiskSections.Options {
        DiskSections.Options(
            showsRemovable: customization.isShown(removableID), showsNetwork: customization.isShown(networkID),
            showsNotMounted: customization.isShown(notMountedID))
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .diskFeature)
    }
}
