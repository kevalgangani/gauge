import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// The hover label with many series (Sensors, Fans) on the smallest chart. Set
/// GAUGE_RENDER_DIR to also write history-hover-five-lines-{light,dark}.png there.
@Suite @MainActor struct HistoryHoverRenderTests {
    /// It never reaches the times under the plot, so with many lines it grows upwards.
    @Test func theReadoutKeepsAboveTheTimes() {
        #expect(HistoryHoverLayer.annotationTop(height: 50, plotHeight: 100) == 4)
        #expect(HistoryHoverLayer.annotationTop(height: 92, plotHeight: 100) == 4)
        #expect(HistoryHoverLayer.annotationTop(height: 86, plotHeight: 60) == -30)
    }

    /// Sensors' temperatures in a dropdown, whose plot is only 60 pt tall: the readout reaches over its
    /// top with the lines there is no room for, and leaves the times under it alone.
    @Test func fourLinesInADropdownShowEveryValue() throws {
        func image(hovered: Bool) throws -> NSBitmapImageRep {
            let view = chart(lines: 4, isCompact: true, hovered: hovered).padding(.top, 40)
            return try #require(ViewRenderer.image(of: view, width: 292, isDark: false))
        }
        let plain = try image(hovered: false)
        let hovered = try image(hovered: true)
        func differs(_ rows: Range<Int>) -> Bool {
            let scale = hovered.pixelsWide / 292
            return rows.contains { row in
                (0..<hovered.pixelsWide).contains {
                    hovered.colorAt(x: $0, y: row * scale) != plain.colorAt(x: $0, y: row * scale)
                }
            }
        }
        #expect(differs(16..<36))
        #expect(!differs(101..<(100 + Int(HistoryPlot.timeAxisHeight))))
        try ViewRenderer.write(
            chart(lines: 4, isCompact: true, hovered: true).padding(.top, 40), named: "history-hover-compact",
            width: 292)
    }

    @Test func fiveLinesAtMinimumHeightRenderWithHoverPinned() throws {
        let view = chart(lines: 5, isCompact: false, hovered: true)
            .padding(20)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color(nsColor: .windowBackgroundColor))
        let image = try #require(ViewRenderer.image(of: view, width: 600, isDark: false))
        #expect(image.size.width == 600)
        try ViewRenderer.write(view, named: "history-hover-five-lines", width: 600)
    }

    /// The moment all charts end at. A minute later the times under them stand elsewhere.
    private let now = Date.now

    private func chart(lines count: Int, isCompact: Bool, hovered: Bool) -> some View {
        let colors: [Color] = [.blue, .purple, .teal, .cyan, .mint].dropLast(5 - count)
        let lines = colors.indices.map {
            HistoryLine(seriesKey: "s\($0)", label: "Sensor \($0 + 1)", color: colors[$0])
        }
        let spec = HistoryChartSpec(
            id: "sensors", title: "Sensors", layout: .lines(lines), scale: .peak(floor: 100), format: { "\(Int($0))°" })
        let end = HistoryRange.day.bucketStart(Int64(now.timeIntervalSince1970))
        let points = Dictionary(
            uniqueKeysWithValues: lines.indices.map { index in
                (
                    "s\(index)",
                    (0..<1_440).map { step in
                        let value = 40 + Double(index * 8) + 10 * sin(Double(step) / 90)
                        return HistoryPoint(
                            time: end - Int64(1_439 - step) * 60, min: value - 3, average: value, max: value + 3,
                            count: 1)
                    }
                )
            })
        return HistoryChartView(
            model: HistoryChartModel(spec: spec, range: .day, points: points), now: now, isCompact: isCompact,
            hoverTime: hovered ? end - 6 * 3_600 : nil)
    }
}
