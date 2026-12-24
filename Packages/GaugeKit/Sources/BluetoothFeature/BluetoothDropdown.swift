import GaugeCore
import GaugeUI
import SwiftUI

/// What Settings can change in the Bluetooth dropdown.
enum BluetoothDropdown {
    /// The sections, top to bottom by default.
    static let sections = [
        // The place other modules have their overview in, with its id: what is on top of the dropdown, and what
        // Combined shows.
        DropdownSection(
            id: DropdownSection.overview.id, title: LocalizedStringResource("Devices", bundle: .bluetoothFeature)),
        DropdownSection.apps,
    ]

    /// The Bluetooth dropdown's customization, read from `settings`, with an empty apps row.
    @MainActor static func customization(settings: SettingsStore) -> DropdownCustomization {
        DropdownCustomization(
            featureID: BluetoothMonitor.id, sections: sections, colorWells: [.sectionTitles], defaultApps: [],
            settings: settings,
            present: { [DropdownSection.overview.id] })
    }
}
