import GaugeCore
import GaugeUI
import SwiftUI

/// What Settings can change in the Clock dropdown.
enum ClockDropdown {
    static let calendarID = "calendar"
    static let worldClocksID = "worldClocks"

    /// The sections, top to bottom by default.
    static let sections = [
        DropdownSection.overview,
        DropdownSection(id: calendarID, title: resource("Calendar")),
        DropdownSection(
            id: worldClocksID, title: resource("World clocks"),
            note: resource("Choose cities and time zones in [Options](tab:options)."), isInCombined: true),
        DropdownSection.apps,
    ]

    /// The ids of the sections with something to show; the apps row needs none.
    static func present(hasCities: Bool) -> Set<String> {
        Set([DropdownSection.overview.id, calendarID] + (hasCities ? [worldClocksID] : []))
    }

    /// The calendar's mark on today.
    static let today = DropdownColorWell(id: "today", title: resource("Today"), defaultColor: GaugeColor.today)

    /// Every colour Settings offers.
    static let colorWells = [today, .sectionTitles]

    /// The Clock dropdown's customization, read from `settings`, with an empty apps row.
    @MainActor static func customization(
        settings: SettingsStore, preferences: ClockPreferences, place: ClockPlace
    ) -> DropdownCustomization {
        DropdownCustomization(
            featureID: ClockMonitor.id, sections: sections, colorWells: colorWells, defaultApps: [],
            settings: settings,
            present: {
                present(hasCities: !ClockCity.known(preferences.cities, locale: place.locale).isEmpty)
            })
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .clockFeature)
    }
}
