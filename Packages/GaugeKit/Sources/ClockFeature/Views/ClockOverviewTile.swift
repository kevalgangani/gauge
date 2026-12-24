import GaugeUI
import SwiftUI

/// The local time on top: a clock face, or a ring of how much of the day has passed.
///
/// In a Combined summary the face or ring is small, with the time and weekday beside it.
struct ClockOverviewTile: View {
    let today: LocalDay
    let style: ClockOverviewStyle

    @Environment(\.isDropdownSummary) private var isSummary
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        OverviewSection {
            leading
        } texts: {
            VStack(alignment: .leading, spacing: isSummary ? 2 : 3) {
                if isSummary {
                    // The face or ring beside it already reads the time.
                    Text(verbatim: today.time).monospacedDigit().accessibilityHidden(true)
                    Text(verbatim: today.weekday).foregroundStyle(.secondary)
                } else if style == .face {
                    faceTexts
                } else {
                    ringTexts
                }
            }
            .lineLimit(1)
            // A date is longer in some languages than the room beside the face.
            .minimumScaleFactor(0.75)
        }
    }

    @ViewBuilder private var leading: some View {
        switch style {
        case .face:
            let parts = today.calendar.dateComponents([.hour, .minute, .second], from: today.date)
            ClockFaceView(
                hour: parts.hour ?? 0, minute: parts.minute ?? 0, second: isSummary ? nil : parts.second,
                isDay: ClockDaylight.isDay(today.date, in: today.calendar.timeZone),
                // The ring's size, so the two tops are the same.
                diameter: RingView.diameter(isSummary: isSummary), showsNumerals: !isSummary, locale: today.locale
            )
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(Text("Time", bundle: .module))
            .accessibilityValue(Text(verbatim: today.time))
        case .ring:
            RingView(
                parts: [RingPart(fraction: today.dayShare, color: palette.color(ClockDropdown.today))],
                valueText: today.shortTime, label: LocalizedStringResource("Time", bundle: .clockFeature)
            )
            // The ring has no room for "AM" or "PM"; VoiceOver has.
            .accessibilityValue(Text(verbatim: today.time))
        }
    }

    private var bigTime: Text {
        today.timeParts.enumerated().reduce(Text(verbatim: "")) { text, part in
            let gap = part.offset == 0 ? "" : " "
            let piece = Text(verbatim: gap + part.element.text)
                .font(.system(size: part.element.isPeriod ? 16 : 38, weight: .semibold, design: .rounded))
            return text + (part.element.isPeriod ? piece.foregroundStyle(.secondary) : piece)
        }
    }

    @ViewBuilder private var faceTexts: some View {
        // The face beside it already reads the time.
        bigTime.monospacedDigit().minimumScaleFactor(0.7).accessibilityHidden(true)
        Text(verbatim: today.weekday).font(.body.weight(.semibold))
        Text(verbatim: today.dateAndWeek).font(.body).foregroundStyle(.secondary)
    }

    @ViewBuilder private var ringTexts: some View {
        Text(verbatim: today.weekday).font(.title3.weight(.semibold))
        Text(verbatim: today.fullDate).font(.body).foregroundStyle(.secondary)
        Text(verbatim: today.week).font(.body.weight(.semibold)).padding(.top, 4)
        Text(verbatim: today.passed).font(.body).foregroundStyle(.secondary)
    }
}
