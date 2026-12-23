import GaugeCore
import GaugeUI
import SwiftUI

/// What Edit Dropdown can change in the Bluetooth dropdown.
enum BluetoothDropdown {
    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection(id: "overview", title: LocalizedStringResource("Overview", bundle: .bluetoothFeature)),
        DropdownSection.apps,
    ]

    /// The Bluetooth dropdown's customization, read from `settings`, with an empty apps row.
    @MainActor static func customization(settings: SettingsStore) -> DropdownCustomization {
        DropdownCustomization(
            featureID: BluetoothMonitor.id, sections: sections, colorWells: [.sectionTitles], defaultApps: [],
            settings: settings)
    }
}
