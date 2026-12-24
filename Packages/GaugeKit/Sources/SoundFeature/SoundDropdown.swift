import GaugeCore
import GaugeUI
import SwiftUI

/// What Edit Dropdown can change in the Sound dropdown: its sections, in today's order.
enum SoundDropdown {
    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection(id: "outputs", title: resource("Output")),
        DropdownSection(id: "mixer", title: resource("App Volume")),
        DropdownSection(id: "input", title: resource("Microphone")),
        DropdownSection.apps,
    ]

    /// Every colour Edit Dropdown offers.
    static let colorWells = [DropdownColorWell.sectionTitles]

    /// The Sound dropdown's customization, with Audio MIDI Setup in the apps row.
    @MainActor static func customization(settings: SettingsStore = SettingsStore()) -> DropdownCustomization {
        DropdownCustomization(
            featureID: SoundMonitor.id, sections: sections, colorWells: colorWells,
            defaultApps: [SoundMonitor.audioMIDISetupBundleID], settings: settings,
            // Read once the module's redesign is in; it says then which are there.
            present: { Set(sections.map(\.id)) })
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .soundFeature)
    }
}
