import GaugeUI
import SwiftUI

/// The month of `today` in whole weeks, today marked.
struct ClockCalendarTile: View {
    let today: Date
    let calendar: Calendar
    let locale: Locale
    let todayColor: Color

    private static let columns = Array(repeating: GridItem(.flexible()), count: 7)

    var body: some View {
        Tile(title: nil) {
            Text(verbatim: monthTitle)
                .font(.headline)
            LazyVGrid(columns: Self.columns, spacing: 6) {
                ForEach(Array(MonthGrid.weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) { _, symbol in
                    Text(verbatim: symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                ForEach(MonthGrid.days(of: today, today: today, calendar: calendar)) { day in
                    cell(day)
                }
            }
        }
    }

    private var monthTitle: String {
        today.formatted(format.month(.wide).year())
    }

    private var format: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    private func cell(_ day: MonthDay) -> some View {
        Text(verbatim: day.date.formatted(format.day()))
            .monospacedDigit()
            .foregroundStyle(day.isToday ? AnyShapeStyle(.white) : AnyShapeStyle(day.isInMonth ? .primary : .secondary))
            .frame(width: 24, height: 24)
            .background { if day.isToday { Circle().fill(todayColor) } }
            .accessibilityLabel(Text(verbatim: day.date.formatted(format.weekday(.wide).day().month(.wide))))
            .accessibilityAddTraits(day.isToday ? .isSelected : [])
    }
}
