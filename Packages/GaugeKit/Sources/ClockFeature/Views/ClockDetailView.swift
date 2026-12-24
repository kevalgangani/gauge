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

    /// Given the day alone, so a tick doesn't build the month again.
    var calendarTile: ClockCalendarTile {
        ClockCalendarTile(
            model: model, calendar: calendar, locale: place.locale, today: calendar.startOfDay(for: model.now))
    }

    var body: some View {
        let rows = ClockRow.rows(at: model.now, preferences: preferences, place: place)
        SectionedDropdown(customization: customization, sections: ClockDropdown.sections) {
            DropdownHeader(title: ClockMonitor.displayName)
        } section: { id in
            switch id {
            case DropdownSection.overview.id:
                ClockOverviewTile(today: today, style: preferences.overviewStyle)
            case ClockDropdown.calendarID:
                calendarTile.equatable()
            case ClockDropdown.worldClocksID:
                WorldClocksTile(rows: rows, today: today, style: preferences.cityStyle)
            default: EmptyView()
            }
        }
        // The time isn't monitoring: it goes on while that is paused.
        .environment(\.isMonitoringPaused, false)
    }
}
