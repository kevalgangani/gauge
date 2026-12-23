import GaugeUI
import SwiftUI

/// The world clocks, as day and night bars or as small clock faces.
struct WorldClocksTile: View {
    let rows: [ClockRow]
    /// How much of the local day has passed: where "now" is on every bar.
    let dayShare: Double
    let style: ClockCityStyle

    private static let columns = Array(repeating: GridItem(.flexible(), alignment: .top), count: 3)

    var body: some View {
        Tile(title: LocalizedStringResource("World clocks", bundle: .clockFeature)) {
            switch style {
            case .bars:
                VStack(spacing: 11) { ForEach(rows) { bar($0) } }
            case .faces:
                LazyVGrid(columns: Self.columns, spacing: 12) { ForEach(rows) { face($0) } }
            }
        }
    }

    private func bar(_ row: ClockRow) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                // A long name is cut first, then the difference; never the time.
                Text(verbatim: row.name).font(.body.weight(.semibold))
                Text(verbatim: row.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                Text(verbatim: row.time)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .fixedSize()
            }
            .lineLimit(1)
            DayNightBar(segments: row.segments, dayShare: dayShare)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: row.spoken))
    }

    private func face(_ row: ClockRow) -> some View {
        VStack(spacing: 0) {
            ClockFaceView(hour: row.hour, minute: row.minute, isDay: row.isDay, diameter: 58)
                .padding(.bottom, 6)
            Text(verbatim: row.name).font(.body.weight(.semibold))
            Text(verbatim: row.time).font(.body.weight(.medium)).monospacedDigit().fixedSize()
            Text(verbatim: row.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .minimumScaleFactor(0.8)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: row.spoken))
    }
}

/// The local day from midnight to midnight, coloured by day and night in a city, with a mark
/// at now.
private struct DayNightBar: View {
    let segments: [DaySegment]
    let dayShare: Double

    private static let barHeight: CGFloat = 7
    private static let markOverhang: CGFloat = 3

    var body: some View {
        Canvas { context, size in
            for segment in segments {
                // Half the gap between segments on each inner edge, so the mark stays true.
                let left = segment.start * size.width + (segment.start > 0 ? 1 : 0)
                let right = segment.end * size.width - (segment.end < 1 ? 1 : 0)
                let rect = CGRect(
                    x: left, y: Self.markOverhang, width: max(right - left, 1), height: Self.barHeight)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: Self.barHeight / 2),
                    with: .color(segment.isDay ? GaugeColor.cityDay : GaugeColor.cityNight))
            }
            let now = min(max(dayShare * size.width, 1.5), size.width - 1.5)
            let mark = CGRect(x: now - 1.5, y: 0, width: 3, height: size.height)
            context.fill(Path(roundedRect: mark, cornerRadius: 1.5), with: .color(.primary))
        }
        .frame(height: Self.barHeight + Self.markOverhang * 2)
    }
}
