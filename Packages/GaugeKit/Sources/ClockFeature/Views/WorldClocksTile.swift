import GaugeUI
import SwiftUI

/// The world clocks, as day and night bars or as small clock faces.
struct WorldClocksTile: View {
    let rows: [ClockRow]
    /// The local day: where "now" is on every bar.
    let today: LocalDay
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
            DayNightBar(segments: row.segments, dayShare: today.dayShare)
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
            Group {
                Text(verbatim: row.offset)
                if let day = row.dayLine { Text(verbatim: day) }
            }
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
struct DayNightBar: View {
    let segments: [DaySegment]
    let dayShare: Double

    private static let barHeight: CGFloat = 7
    /// Night is thinner, so the two are told apart without colour.
    private static let nightHeight: CGFloat = 3
    private static let markOverhang: CGFloat = 3
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let isIncreased = contrast == .increased
        let day = isIncreased ? GaugeColor.cityDayIncreased : GaugeColor.cityDay
        let night = isIncreased ? GaugeColor.cityNightIncreased : GaugeColor.cityNight
        // Shapes and not a `Canvas`, like the clock face.
        return GeometryReader { geometry in
            let size = geometry.size
            ForEach(segments.indices, id: \.self) { index in
                shape(of: segments[index], in: size).fill(segments[index].isDay ? day : night)
            }
            let now = min(max(dayShare * size.width, 1.5), size.width - 1.5)
            Path(roundedRect: CGRect(x: now - 1.5, y: 0, width: 3, height: size.height), cornerRadius: 1.5)
                .fill(.primary)
        }
        // The day runs the way text does.
        .flipsForRightToLeftLayoutDirection(true)
        .frame(height: Self.barHeight + Self.markOverhang * 2)
    }

    private func shape(of segment: DaySegment, in size: CGSize) -> Path {
        // Half the gap between segments on each inner edge, so the mark stays true.
        let left = segment.start * size.width + (segment.start > 0 ? 1 : 0)
        let right = segment.end * size.width - (segment.end < 1 ? 1 : 0)
        let height = segment.isDay ? Self.barHeight : Self.nightHeight
        let rect = CGRect(x: left, y: (size.height - height) / 2, width: max(right - left, 1), height: height)
        return Path(roundedRect: rect, cornerRadius: height / 2)
    }
}
