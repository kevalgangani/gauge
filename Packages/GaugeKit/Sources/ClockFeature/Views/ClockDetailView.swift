import GaugeUI
import SwiftUI

/// The Clock dropdown: the month's calendar and the world clocks.
struct ClockDetailView: View {
    let model: ClockModel
    let preferences: ClockPreferences
    let place: ClockPlace
    /// The user's section order, colours and apps row.
    let customization: DropdownCustomization

    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        DropdownContainer {
            DropdownHeader(title: ClockMonitor.displayName, context: nil, values: [])
        } content: {
            ForEach(DropdownSummary.tiles(customization.visibleSectionIDs, isSummary: isSummary), id: \.self) {
                section($0)
            }
        }
        .environment(\.dropdownPalette, customization.palette)
        // The time isn't monitoring: it goes on while that is paused.
        .environment(\.isMonitoringPaused, false)
    }

    @ViewBuilder
    private func section(_ id: String) -> some View {
        switch id {
        case "calendar":
            ClockCalendarTile(
                today: model.now, calendar: preferences.calendar(from: place.calendar), locale: place.locale,
                todayColor: customization.palette.color(ClockDropdown.today))
        case "worldClocks":
            WorldClocksTile(rows: ClockRow.rows(at: model.now, preferences: preferences, place: place))
        case DropdownSection.appsID:
            if !customization.apps.isEmpty { DropdownAppsTile(bundleIDs: customization.apps) }
        default: EmptyView()
        }
    }
}
