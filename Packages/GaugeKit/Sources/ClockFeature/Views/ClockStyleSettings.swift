import GaugeUI
import SwiftUI

/// The two choices of looks, picked from small pictures beside the dropdown's preview.
struct ClockStyleSettings: View {
    @Bindable var preferences: ClockPreferences
    var place = ClockPlace()

    private static let pickerWidth: CGFloat = 260
    private static let tileHeight: CGFloat = 65

    var body: some View {
        Section {
            row(Text("Top", bundle: .module), note: Text("Your own time", bundle: .module)) {
                PicturePicker(
                    Text("Top", bundle: .module), choices: ClockOverviewStyle.allCases,
                    selected: preferences.overviewStyle, columns: 2, tileHeight: Self.tileHeight,
                    name: name(of:), select: { preferences.overviewStyle = $0 },
                    picture: { ClockOverviewPicture(style: $0, locale: place.locale) })
            }
            row(Text("Cities", bundle: .module), note: Text("World clocks", bundle: .module)) {
                PicturePicker(
                    Text("Cities", bundle: .module), choices: ClockCityStyle.allCases,
                    selected: preferences.cityStyle, columns: 2, tileHeight: Self.tileHeight,
                    name: name(of:), select: { preferences.cityStyle = $0 },
                    picture: { ClockCityPicture(style: $0) })
            }
        } header: {
            Text("Look", bundle: .module)
        }
    }

    /// A title and what it means, centred beside its pictures.
    private func row(_ title: Text, note: Text, @ViewBuilder pictures: () -> some View) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                title
                note.font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            pictures().frame(maxWidth: Self.pickerWidth)
        }
    }

    private func name(of style: ClockOverviewStyle) -> Text {
        switch style {
        case .face: Text("Clock Face", bundle: .module)
        case .ring: Text("Day Ring", bundle: .module)
        }
    }

    private func name(of style: ClockCityStyle) -> Text {
        switch style {
        case .bars: Text("Day and Night", bundle: .module)
        case .faces: Text("Clock Faces", bundle: .module)
        }
    }
}

extension ClockOverviewStyle: Identifiable {
    var id: Self { self }
}

extension ClockCityStyle: Identifiable {
    var id: Self { self }
}

/// A look of the dropdown's top, drawn small with its own views, at 9:41.
private struct ClockOverviewPicture: View {
    let style: ClockOverviewStyle
    let locale: Locale

    private static let diameter: CGFloat = 50

    var body: some View {
        Group {
            switch style {
            case .face:
                ClockFaceView(hour: 9, minute: 41, second: 25, isDay: true, diameter: Self.diameter)
            case .ring:
                let full = RingView.diameter(isSummary: false)
                RingView(
                    parts: [RingPart(fraction: 0.4, color: GaugeColor.today)], valueText: time,
                    label: LocalizedStringResource("Time", bundle: .clockFeature)
                )
                .scaleEffect(Self.diameter / full)
                .frame(width: Self.diameter, height: Self.diameter)
            }
        }
        .accessibilityHidden(true)
    }

    /// 9:41 as the locale writes it, without "AM".
    private var time: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = calendar.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: 9, minute: 41)) ?? Date()
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: .gmt)
        return date.formatted(style.hour(.defaultDigits(amPM: .omitted)).minute())
    }
}

/// A look of the world clocks, drawn small with their own views.
private struct ClockCityPicture: View {
    let style: ClockCityStyle

    /// Three cities' days: where day starts and ends in each.
    private static let days: [[DaySegment]] = [(0.18, 0.66), (0.0, 0.42), (0.6, 1.0)].map { day in
        [
            DaySegment(isDay: false, start: 0, end: day.0), DaySegment(isDay: true, start: day.0, end: day.1),
            DaySegment(isDay: false, start: day.1, end: 1),
        ].filter { $0.end > $0.start }
    }

    var body: some View {
        Group {
            switch style {
            case .bars:
                VStack(spacing: 2) {
                    ForEach(Self.days.indices, id: \.self) { DayNightBar(segments: Self.days[$0], dayShare: 0.4) }
                }
                .frame(width: 96)
            case .faces:
                HStack(spacing: 7) {
                    ClockFaceView(hour: 12, minute: 41, isDay: true, diameter: 27)
                    ClockFaceView(hour: 5, minute: 41, isDay: true, diameter: 27)
                    ClockFaceView(hour: 2, minute: 41, isDay: false, diameter: 27)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
