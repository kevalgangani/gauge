import GaugeUI
import SwiftUI

/// The month calendar, with buttons to step through the months. Its height is the same for
/// months of four, five and six weeks, so the dropdown doesn't jump.
struct ClockCalendarTile: View {
    let model: ClockModel
    let calendar: Calendar
    let locale: Locale

    @Environment(\.dropdownPalette) private var palette

    private static let daysHeight: CGFloat = 150
    private static let week = 7

    private var todayColor: Color { palette.color(ClockDropdown.today) }

    var body: some View {
        Tile(title: nil) {
            VStack(spacing: 4) {
                titleRow
                weekdayRow
                days
            }
        }
    }

    private var titleRow: some View {
        HStack(spacing: 4) {
            Text(verbatim: model.month.title(today: model.now, calendar: calendar, locale: locale))
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            arrow("chevron.left", LocalizedStringResource("Previous month", bundle: .clockFeature), by: -1)
            Button {
                model.month.showToday()
            } label: {
                Text("Today", bundle: .module)
            }
            .controlSize(.small)
            arrow("chevron.right", LocalizedStringResource("Next month", bundle: .clockFeature), by: 1)
        }
    }

    private func arrow(_ symbol: String, _ label: LocalizedStringResource, by months: Int) -> some View {
        Button {
            model.month.step(by: months, today: model.now, calendar: calendar)
        } label: {
            Image(systemName: symbol).frame(width: 22, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(label))
        .help(Text(label))
    }

    private var weekdayRow: some View {
        let todayColumn =
            (calendar.component(.weekday, from: model.now) - calendar.firstWeekday + Self.week) % Self.week
        return HStack(spacing: 0) {
            ForEach(Array(MonthGrid.weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) { column, symbol in
                Text(verbatim: symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(
                        model.month.isCurrent && column == todayColumn
                            ? AnyShapeStyle(todayColor) : AnyShapeStyle(.secondary)
                    )
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var days: some View {
        let days = MonthGrid.days(
            of: model.month.month(today: model.now), today: model.now, calendar: calendar)
        return VStack(spacing: 0) {
            ForEach(Array(stride(from: 0, to: days.count, by: Self.week)), id: \.self) { first in
                HStack(spacing: 0) {
                    ForEach(days[first..<min(first + Self.week, days.count)]) { day in
                        cell(day).frame(maxWidth: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(height: Self.daysHeight)
    }

    private func cell(_ day: MonthDay) -> some View {
        Text(verbatim: MonthGrid.dayNumber(day.date, calendar: calendar, locale: locale))
            .font(.body.weight(day.isToday ? .bold : .medium))
            .monospacedDigit()
            .foregroundStyle(style(of: day))
            .frame(width: 25, height: 25)
            .background { if day.isToday { Circle().fill(todayColor) } }
            .accessibilityLabel(Text(verbatim: ClockSpeech.day(day, calendar: calendar, locale: locale)))
    }

    private func style(of day: MonthDay) -> AnyShapeStyle {
        if day.isToday { return AnyShapeStyle(.white) }
        if !day.isInMonth { return AnyShapeStyle(.tertiary) }
        return calendar.isDateInWeekend(day.date) ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
    }
}
