import GaugeCore
import SwiftUI

/// The drawn part of a history chart: grid, series, axis labels and the hover layer.
///
/// It reads nothing from the hover tracker itself, so moving the pointer redraws only the
/// hover layer and the legend.
struct HistoryPlot: View {
    let model: HistoryChartModel
    /// The right edge of the time axis.
    let now: Date
    /// Whether the grid lines' values stand to the right of the plot.
    var showsValues = true
    let hover: HistoryHoverTracker
    @Environment(\.calendar) private var calendar

    /// The height of the row of time labels under the plot.
    static let timeAxisHeight: CGFloat = 18
    /// Space between a grid line and its label.
    static let labelGap: CGFloat = 6
    /// Room a time label needs before the plot's right edge; a tick closer than this has no label.
    static let timeLabelRoom: CGFloat = 48

    private var window: ClosedRange<Date> {
        now.addingTimeInterval(-TimeInterval(model.range.retention))...now
    }

    var body: some View {
        let valueTicks = HistoryAxis.valueTicks(in: model.domain)
        let timeTicks = HistoryAxis.timeTicks(model.range, in: window, calendar: calendar)
        HStack(alignment: .top, spacing: 0) {
            GeometryReader { proxy in
                let geometry = geometry(in: proxy.size)
                ZStack(alignment: .topLeading) {
                    HistoryGridShape(geometry: geometry, values: valueTicks, times: [])
                        .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    HistoryGridShape(geometry: geometry, values: [], times: timeTicks, timeDrop: Self.timeAxisHeight)
                        .stroke(Color(nsColor: .separatorColor), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    if model.showsZeroRule {
                        HistoryGridShape(geometry: geometry, values: [0], times: [])
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    }
                    ForEach(model.runs) { run in
                        if model.spec.isFilled {
                            HistoryRunShape(geometry: geometry, run: run.marks, isBand: true)
                                .fill(run.color.opacity(0.2))
                        }
                        HistoryRunShape(geometry: geometry, run: run.marks, isBand: false)
                            .stroke(run.color, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    }
                    .clipShape(Rectangle().size(geometry.rect.size))
                    timeLabels(timeTicks, geometry: geometry)
                    HistoryHoverLayer(model: model, geometry: geometry, hover: hover)
                        .frame(width: geometry.rect.width, height: geometry.rect.height)
                }
            }
            if showsValues {
                valueLabels(valueTicks)
                    .padding(.bottom, Self.timeAxisHeight)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func geometry(in size: CGSize) -> HistoryPlotGeometry {
        HistoryPlotGeometry(
            times: window.lowerBound.timeIntervalSince1970...window.upperBound.timeIntervalSince1970,
            values: model.domain,
            rect: CGRect(x: 0, y: 0, width: size.width, height: max(size.height - Self.timeAxisHeight, 0)))
    }

    /// The time of each tick, to the right of its line in the row under the plot.
    private func timeLabels(_ ticks: [Date], geometry: HistoryPlotGeometry) -> some View {
        let style = HistoryAxis.timeLabelStyle(for: model.range)
        let labelled = ticks.filter { geometry.xPosition(of: $0) <= geometry.rect.maxX - Self.timeLabelRoom }
        return ForEach(labelled, id: \.self) { tick in
            Text(tick, format: style)
                .fixedSize()
                .frame(height: Self.timeAxisHeight, alignment: .bottom)
                .offset(x: geometry.xPosition(of: tick) + Self.labelGap / 2, y: geometry.rect.maxY)
        }
    }

    /// The value of each grid line, right of the plot and centred on its line. Hidden copies
    /// of every label give the column the width of the widest one.
    private func valueLabels(_ ticks: [Double]) -> some View {
        ZStack(alignment: .leading) {
            ForEach(ticks, id: \.self) { tick in
                Text(verbatim: label(tick)).hidden()
            }
        }
        .padding(.leading, Self.labelGap)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            GeometryReader { proxy in
                let geometry = HistoryPlotGeometry(
                    times: 0...1, values: model.domain, rect: CGRect(origin: .zero, size: proxy.size))
                ForEach(ticks, id: \.self) { tick in
                    Text(verbatim: label(tick))
                        .fixedSize()
                        .frame(height: 0)
                        .offset(x: Self.labelGap, y: geometry.yPosition(of: tick))
                }
            }
        }
    }

    private func label(_ value: Double) -> String {
        model.spec.format(model.isMirrored ? abs(value) : value)
    }
}

/// The grid lines of a history chart: one across the plot per value and one down it per time.
private struct HistoryGridShape: Shape {
    let geometry: HistoryPlotGeometry
    let values: [Double]
    let times: [Date]
    /// How far the time lines run below the plot, into the row of time labels.
    var timeDrop: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let plot = geometry.rect
        for value in values {
            // Half a point in, so a 1 pt line at the plot's edge isn't cut in half.
            let yValue = min(max(geometry.yPosition(of: value), plot.minY + 0.5), plot.maxY - 0.5)
            path.move(to: CGPoint(x: plot.minX, y: yValue))
            path.addLine(to: CGPoint(x: plot.maxX, y: yValue))
        }
        for time in times {
            let xValue = geometry.xPosition(of: time)
            path.move(to: CGPoint(x: xValue, y: plot.minY))
            path.addLine(to: CGPoint(x: xValue, y: plot.maxY + timeDrop))
        }
        return path
    }
}

/// One continuous run of a series: its low-to-high band or its average line.
private struct HistoryRunShape: Shape {
    let geometry: HistoryPlotGeometry
    let run: [HistoryMark]
    let isBand: Bool

    func path(in rect: CGRect) -> Path {
        isBand ? geometry.band(through: run) : geometry.line(through: run)
    }
}
