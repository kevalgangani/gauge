import GaugeCore
import GaugeUI
import SwiftUI

/// What can be changed about the Disk dropdown: its sections and the colours of its ring,
/// activity graph and capacity bars.
///
/// Network disks, Removable disks and Not mounted keep their shown flags under the keys of the
/// Options toggles that came first (`disk.showNetwork`, `disk.showRemovable`,
/// `disk.showNotMounted`), so what was saved then still holds.
enum DiskDropdown {
    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection.overview,
        DropdownSection(id: activityID, title: resource("Activity")),
        DropdownSection(id: volumesID, title: resource("Disks"), isInCombined: true),
        DropdownSection(
            id: networkID, title: resource("Network disks"), visibilityKey: "disk.showNetwork", isInCombined: true),
        DropdownSection(
            id: removableID, title: resource("Removable disks"), visibilityKey: "disk.showRemovable",
            isInCombined: true),
        DropdownSection(
            id: notMountedID, title: resource("Not mounted"), isShownByDefault: false,
            visibilityKey: "disk.showNotMounted"),
        DropdownSection.apps,
    ]

    /// The activity graph's id.
    static let activityID = "activity"
    /// The Disks section's id.
    static let volumesID = "volumes"
    /// The Network disks section's id.
    static let networkID = "networkDisks"
    /// The Removable disks section's id.
    static let removableID = "removable"
    /// The Not mounted section's id.
    static let notMountedID = "notMounted"

    /// Reads in the activity graph.
    static let read = DropdownColorWell(id: "read", title: resource("Read"), defaultColor: GaugeColor.diskRead)
    /// Writes in the activity graph.
    static let write = DropdownColorWell(id: "write", title: resource("Write"), defaultColor: GaugeColor.diskWrite)
    /// The used part of the ring and of each volume's bar.
    static let used = DropdownColorWell(id: "used", title: resource("Used"), defaultColor: GaugeColor.capacity)

    /// Every colour Edit Dropdown offers.
    static let colorWells = [read, write, used, .sectionTitles]

    /// The Disk dropdown's customization, read from `settings`, with Disk Utility in the apps row.
    /// What its sections have in them follows `model`.
    @MainActor static func customization(settings: SettingsStore, model: DiskModel) -> DropdownCustomization {
        weak var made: DropdownCustomization?
        let customization = DropdownCustomization(
            featureID: DiskMonitor.id, sections: sections, colorWells: colorWells,
            defaultApps: [DiskMonitor.diskUtilityBundleID], settings: settings,
            present: { made.map { DiskSections.present(model: model, customization: $0) } ?? [] })
        made = customization
        return customization
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .diskFeature)
    }
}
