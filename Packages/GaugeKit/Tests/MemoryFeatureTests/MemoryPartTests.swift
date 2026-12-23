import GaugeCore
import GaugeUI
import SystemKit
import Testing

@testable import MemoryFeature

/// Pins the parts that the ring, the graph and the breakdown share.
@Suite @MainActor struct MemoryPartTests {
    private let usage = memoryUsage(from: fixtureStatistics(), physicalBytes: fixturePhysicalBytes)

    private func shares(of usage: MemoryUsage, palette: DropdownPalette = DropdownPalette()) -> [RingPart] {
        MemoryPart.shares(of: usage, palette: palette)
    }

    @Test func sharesArePhysicalFractionsInOrderAndColour() {
        #expect(shares(of: usage).map(\.fraction) == [0.25, 0.125, 0.0625])
        #expect(
            shares(of: usage).map(\.color)
                == [GaugeColor.memoryApp, GaugeColor.memoryWired, GaugeColor.memoryCompressed])
        #expect(shares(of: usage).map(\.fill) == [1, 1, 1])
    }

    @Test func ringBarAndGraphTakeTheUsersColours() {
        let red = RGBAColor(red: 1, green: 0, blue: 0)
        let palette = DropdownPalette(overrides: ["wired": red])
        #expect(shares(of: usage, palette: palette).map { $0.color.rgbaColor == red } == [false, true, false])
        let series = MemoryPart.series(for: [usage], palette: palette)
        #expect(series.map(\.color) == shares(of: usage, palette: palette).map(\.color))
        #expect(series.map(\.id) == ["app", "wired", "compressed"])
        #expect(series.compactMap(\.label).map { String(localized: $0) } == ["App", "Wired", "Compressed"])
    }

    @Test func partsLargerThanMemoryAreScaledToFit() {
        let overfull = memoryUsage(
            from: fixtureStatistics(wiredPages: 1_048_576, compressorPages: 524_288),
            physicalBytes: fixturePhysicalBytes)
        let fractions = shares(of: overfull).map(\.fraction)
        #expect(abs(fractions.reduce(0, +) - 1) < 1e-9)
        // App 4, Wired 16 and Compressed 8 GiB keep their 1 : 4 : 2 ratios.
        #expect(abs(fractions[1] / fractions[0] - 4) < 1e-9)
        #expect(abs(fractions[2] / fractions[0] - 2) < 1e-9)
    }

    @Test func unknownMemoryHasNoShares() {
        #expect(shares(of: memoryUsage(from: fixtureStatistics(), physicalBytes: 0)).isEmpty)
    }

    @Test func theTopOfTheStackIsTheMenuBarsNumber() async throws {
        let model = MemoryModel(
            reader: FakeMemoryReader([.success(memorySnapshot(at: 0)), .success(memorySnapshot(at: 2))]))
        await model.sample()
        await model.sample()
        let used = try #require(MemoryMonitor.menuBarReading(model).fraction)
        let series = MemoryPart.series(for: model.usageHistory.elements, palette: DropdownPalette())
        #expect(series.map(\.values.count) == [2, 2, 2])
        let top = try #require(HistoryChart.stackedPoints(series).filter { $0.index == 1 }.map(\.upper).max())
        #expect(abs(top - used) < 1e-9)
    }

    @Test func aLevelThatNeedsAttentionIsNamedAndMarked() {
        let levels: [MemoryPressure] = [.normal, .warning, .critical]
        #expect(levels.map { String(localized: $0.title) } == ["Normal", "Warning", "Critical"])
        #expect(
            levels.map(\.symbolName)
                == ["waveform.path.ecg", "exclamationmark.triangle.fill", "exclamationmark.triangle.fill"])
    }
}
