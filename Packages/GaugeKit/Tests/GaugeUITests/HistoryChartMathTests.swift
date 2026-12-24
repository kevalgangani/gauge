import Foundation
import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

private func point(_ time: Int64, min: Double = 0, average: Double = 0, max: Double = 0) -> HistoryPoint {
    HistoryPoint(time: time, min: min, average: average, max: max, count: 1)
}

private let percent: @Sendable (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }

private func spec(_ layout: HistoryChartSpec.Layout, scale: HistoryScale) -> HistoryChartSpec {
    HistoryChartSpec(id: "test", title: "Test", layout: layout, scale: scale, format: percent)
}

private let cpu = HistoryLine(seriesKey: "cpu", label: "CPU", color: .blue)
private let up = HistoryLine(seriesKey: "up", label: "Upload", color: .red)
private let down = HistoryLine(seriesKey: "down", label: "Download", color: .blue)

@Suite struct HistoryChartMathTests {
    @Test func fixedScaleIsUsedAsIs() {
        let domain = HistoryChartMath.domain(
            .fixed(0...1), layout: .lines([cpu]), points: ["cpu": [point(0, max: 5)]])
        #expect(domain == 0...1)
    }

    @Test func peakScaleUsesTheLargestMaxWithAFloor() {
        let points = ["cpu": [point(0, max: 200), point(60, max: 3e6)]]
        #expect(HistoryChartMath.domain(.peak(floor: 1e6), layout: .lines([cpu]), points: points) == 0...3e6)
        let small = ["cpu": [point(0, max: 10), point(60, max: 10)]]
        #expect(HistoryChartMath.domain(.peak(floor: 1e6), layout: .lines([cpu]), points: small) == 0...1e6)
    }

    @Test func mirroredDomainIsSymmetric() {
        let points = ["up": [point(0, max: 4e6)], "down": [point(0, max: 1e6)]]
        let domain = HistoryChartMath.domain(
            .peak(floor: 1), layout: .mirrored(up: up, down: down), points: points)
        #expect(domain == -4e6...4e6)
    }

    @Test func signedPeakCoversNegativeValues() {
        let points = ["cpu": [point(0, min: -30, average: -5, max: 2), point(60, min: 0, average: 6, max: 12)]]
        let domain = HistoryChartMath.domain(.signedPeak(floor: 10), layout: .lines([cpu]), points: points)
        #expect(domain == -30...30)
    }

    @Test func nearestFindsTheClosestPointWithinTheThreshold() {
        let points = [point(0), point(60), point(120)]
        #expect(HistoryChartMath.nearest(points, to: 70, within: 180)?.time == 60)
        #expect(HistoryChartMath.nearest(points, to: 1_000, within: 180) == nil)
        #expect(HistoryChartMath.nearest([], to: 0, within: 180) == nil)
    }

    @Test func summaryReadsAverageAndPeakPerLine() {
        let points = ["cpu": [point(0, average: 0.2, max: 0.9), point(60, average: 0.3, max: 0.5)]]
        let summary = HistoryChartMath.summary(spec(.lines([cpu]), scale: .fixed(0...1)), points: points)
        #expect(summary == ["CPU: average 25%, peak 90%."])
    }

    @Test func timeStyleAddsTheDayForWeekAndMonth() {
        // 2023-11-14 14:05 UTC, a Tuesday.
        let date = Date(timeIntervalSince1970: 1_699_970_700)
        func formatted(_ range: HistoryRange, _ locale: String) -> String {
            var style = HistoryChartMath.timeStyle(for: range).locale(Locale(identifier: locale))
            style.timeZone = TimeZone(identifier: "UTC") ?? .gmt
            return date.formatted(style)
        }
        // The clock follows the locale: 24-hour in en_GB, 12-hour with AM/PM in en_US.
        #expect(formatted(.hour, "en_GB") == "14:05")
        #expect(formatted(.hour, "en_US").hasPrefix("2:05"))
        #expect(!formatted(.hour, "en_US").contains("Tue"))
        #expect(formatted(.week, "en_US").contains("Tue"))
        #expect(formatted(.month, "en_US").contains("Tue"))
    }

    @Test func sentencesAreReadAsOneText() {
        #expect(HistoryChartMath.text(of: []) == "")
        #expect(HistoryChartMath.text(of: ["One.", "Two.", "Three."]) == "One. Two. Three.")
    }
}
