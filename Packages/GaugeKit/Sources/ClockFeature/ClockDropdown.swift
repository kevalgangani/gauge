import GaugeCore
import GaugeUI
import SwiftUI

/// What Edit Dropdown can change in the Clock dropdown.
enum ClockDropdown {
    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection(id: "calendar", title: resource("Calendar")),
        DropdownSection(id: "worldClocks", title: resource("World clocks")),
        DropdownSection.apps,
    ]

    /// The calendar's mark on today.
    static let today = DropdownColorWell(id: "today", title: resource("Today"), defaultColor: GaugeColor.today)

    /// Every colour Edit Dropdown offers.
    static let colorWells = [today, .sectionTitles]

    /// The Clock dropdown's customization, read from `settings`, with an empty apps row.
    @MainActor static func customization(settings: SettingsStore) -> DropdownCustomization {
        DropdownCustomization(
            featureID: ClockMonitor.id, sections: sections, colorWells: colorWells, defaultApps: [],
            settings: settings)
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .clockFeature)
    }
}
