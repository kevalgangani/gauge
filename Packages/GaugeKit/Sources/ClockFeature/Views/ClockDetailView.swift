import GaugeUI
import SwiftUI

/// The Clock dropdown: the local time, the calendar and the world clocks, in the chosen looks.
struct ClockDetailView: View {
    let model: ClockModel
    let preferences: ClockPreferences
    let place: ClockPlace
    /// The user's section order, colours and apps row.
    let customization: DropdownCustomization

    private var calendar: Calendar { preferences.calendar(in: place) }

    private var today: LocalDay {
        LocalDay(date: model.now, calendar: calendar, locale: place.locale)
    }

    var body: some View {
        let rows = ClockRow.rows(at: model.now, preferences: preferences, place: place)
        SectionedDropdown(
            customization: customization, sections: ClockDropdown.sections,
            present: ClockDropdown.present(hasCities: !rows.isEmpty)
        ) {
            // The header draws no value; Combined shows it beside the module's name.
            DropdownHeader(title: ClockMonitor.displayName, context: nil, value: today.time, unit: nil)
        } section: { id in
            switch id {
            case DropdownSection.overview.id:
                ClockOverviewTile(today: today, style: preferences.overviewStyle)
            case "calendar":
                // Given the day alone, so a tick doesn't build the month again.
                ClockCalendarTile(
                    model: model, calendar: calendar, locale: place.locale,
                    today: calendar.startOfDay(for: model.now)
                )
                .equatable()
            case "worldClocks":
                WorldClocksTile(rows: rows, today: today, style: preferences.cityStyle)
            default: EmptyView()
            }
        }
        // The time isn't monitoring: it goes on while that is paused.
        .environment(\.isMonitoringPaused, false)
    }
}
