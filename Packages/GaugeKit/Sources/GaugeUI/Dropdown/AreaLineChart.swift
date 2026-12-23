import SwiftUI

/// The shared body of ``HistoryChart`` and ``MirroredChart``: a filled band and a line per
/// series, drawn as plain paths (see ``ChartGeometry``).
///
/// The chart is one VoiceOver element whose value is the caller's summary of the raw
/// series (not the plotted, stacked or negated values).
struct AreaLineChart: View {
    let points: [StackedPoint]
    let colors: [String: Color]
    let sampleCount: Int
    let domain: ClosedRange<Double>
    let showsCentreLine: Bool
    /// Whether the band below each line is filled.
    var isFilled = true
    let label: LocalizedStringResource
    let summary: [String]
    let isAvailable: Bool

    private static let height: CGFloat = 60
    private static let lineWidth: CGFloat = 1.5
    private static let areaOpacity = 0.3

    private var accessibilityValue: Text {
        summary.isEmpty
            ? Text("No data", bundle: .module)
            : Text(verbatim: summary.formatted(.list(type: .and, width: .narrow)))
    }

    /// `points` split by series, in the order each series first appears.
    nonisolated static func grouped(_ points: [StackedPoint]) -> [(series: String, points: [StackedPoint])] {
        var order: [String] = []
        var bySeries: [String: [StackedPoint]] = [:]
        for point in points {
            if bySeries[point.series] == nil { order.append(point.series) }
            bySeries[point.series, default: []].append(point)
        }
        return order.map { ($0, bySeries[$0] ?? []) }
    }

    var body: some View {
        let xDomain = 0...Double(max(sampleCount - 1, 1))
        ZStack {
            guides
            ForEach(Self.grouped(points), id: \.series) { series, points in
                let color = colors[series] ?? .accentColor
                let shape = SeriesShape(points: points, xDomain: xDomain, yDomain: domain)
                if isFilled { shape.band.fill(color.opacity(Self.areaOpacity)) }
                shape.line.stroke(color, style: StrokeStyle(lineWidth: Self.lineWidth, lineJoin: .round))
            }
        }
        .frame(height: Self.height)
        .dimmedWhenUnavailable(!isAvailable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(accessibilityValue)
    }
}

extension AreaLineChart {
    /// A line for zero, and for a graph that grows from the bottom dashed ones at the top and halfway.
    @ViewBuilder private var guides: some View {
        let color = Color(nsColor: .separatorColor)
        RuleShape(value: showsCentreLine ? 0 : domain.lowerBound, domain: domain).stroke(color, lineWidth: 1)
        if !showsCentreLine {
            ForEach([(domain.lowerBound + domain.upperBound) / 2, domain.upperBound], id: \.self) { value in
                RuleShape(value: value, domain: domain)
                    .stroke(color, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
        }
    }
}

/// One series' band (between its lower and upper edges) or the line along its upper edge.
private struct SeriesShape: Shape {
    enum Part {
        case band
        case line
    }

    let points: [StackedPoint]
    let xDomain: ClosedRange<Double>
    let yDomain: ClosedRange<Double>
    var part = Part.line

    var band: SeriesShape { SeriesShape(points: points, xDomain: xDomain, yDomain: yDomain, part: .band) }
    var line: SeriesShape { SeriesShape(points: points, xDomain: xDomain, yDomain: yDomain, part: .line) }

    func path(in rect: CGRect) -> Path {
        let upper = points.map { place($0.index, $0.upper, in: rect) }
        switch part {
        case .line: return ChartGeometry.line(through: upper)
        case .band: return ChartGeometry.band(upper: upper, lower: points.map { place($0.index, $0.lower, in: rect) })
        }
    }

    private func place(_ index: Int, _ value: Double, in rect: CGRect) -> CGPoint {
        let clamped = min(max(value, yDomain.lowerBound), yDomain.upperBound)
        return ChartGeometry.point(x: Double(index), y: clamped, xDomain: xDomain, yDomain: yDomain, in: rect)
    }
}

/// A horizontal line across the chart at `value`.
private struct RuleShape: Shape {
    let value: Double
    let domain: ClosedRange<Double>

    func path(in rect: CGRect) -> Path {
        let place = ChartGeometry.point(x: 0, y: value, xDomain: 0...1, yDomain: domain, in: rect).y
        // Half a point in, so a 1 pt line at the edge isn't cut in half.
        let height = min(max(place, rect.minY + 0.5), rect.maxY - 0.5)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: height))
        path.addLine(to: CGPoint(x: rect.maxX, y: height))
        return path
    }
}
