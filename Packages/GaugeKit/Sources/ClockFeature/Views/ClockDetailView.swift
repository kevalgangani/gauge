import GaugeUI
import SwiftUI

/// The Clock dropdown: the local time, the calendar and the world clocks, in the chosen looks.
struct ClockDetailView: View {
    let model: ClockModel
    let preferences: ClockPreferences
    let place: ClockPlace
    /// The user's section order, colours and apps row.
    let customization: DropdownCustomization

    private var calendar: Calendar {
        var calendar = preferences.calendar(from: place.calendar)
        calendar.timeZone = place.timeZone
        return calendar
    }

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
                ClockCalendarTile(model: model, calendar: calendar, locale: place.locale)
            case "worldClocks":
                WorldClocksTile(rows: rows, dayShare: today.dayShare, style: preferences.cityStyle)
            default: EmptyView()
            }
        }
        // The time isn't monitoring: it goes on while that is paused.
        .environment(\.isMonitoringPaused, false)
    }
}
