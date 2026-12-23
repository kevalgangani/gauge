import AppKit
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import MemoryFeature

@Suite @MainActor struct MemoryGraphTileTests {
    private let gib: UInt64 = 1 << 30
    private let fixtureUsage = memoryUsage(from: fixtureStatistics(), physicalBytes: fixturePhysicalBytes)

    private func usage(app: UInt64, wired: UInt64, compressed: UInt64, physical: UInt64) -> MemoryUsage {
        let used = app + wired + compressed
        return MemoryUsage(
            physicalBytes: physical, appBytes: app, wiredBytes: wired, compressedBytes: compressed, cachedBytes: 0,
            usedBytes: used, usedFraction: min(Double(used) / Double(max(physical, 1)), 1))
    }

    private func numbers(_ shares: MemoryShares) -> [Int] {
        [shares.app, shares.wired, shares.compressed, shares.free]
    }

    // MARK: - Shares

    @Test func sharesOfTheFixture() throws {
        // App 4, Wired 2, Compressed 1 of 16 GiB: 25%, 12.5% and 6.25%, 43.75% used.
        let shares = try #require(MemoryShares(fixtureUsage))
        #expect(numbers(shares) == [25, 13, 6, 56])
    }

    /// Users compare the legend with the header, so it may never be off by the odd 1%.
    @Test func sharesAlwaysAddUpToTheHeader() throws {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<5_000 {
            let physical = [8, 16, 24, 36, 64, 128].randomElement(using: &generator)! * gib
            let app = UInt64.random(in: 0...physical * 6 / 10, using: &generator)
            let wired = UInt64.random(in: 0...physical * 2 / 10, using: &generator)
            let compressed = UInt64.random(in: 0...physical * 2 / 10, using: &generator)
            let usage = usage(app: app, wired: wired, compressed: compressed, physical: physical)
            let shares = try #require(MemoryShares(usage))
            #expect(Formatters.percent(Double(shares.used) / 100) == Formatters.percent(usage.usedFraction))
            #expect(shares.used + shares.free == 100)
            for (share, bytes) in [(shares.app, app), (shares.wired, wired), (shares.compressed, compressed)] {
                #expect(abs(Double(share) - Double(bytes) / Double(physical) * 100) <= 1.5)
            }
        }
    }

    @Test func partsLargerThanMemoryAreScaledToFit() throws {
        let shares = try #require(
            MemoryShares(usage(app: 12 * gib, wired: 4 * gib, compressed: 4 * gib, physical: 16 * gib)))
        #expect(numbers(shares) == [60, 20, 20, 0])
    }

    @Test func unknownMemoryHasNoShares() {
        #expect(MemoryShares(usage(app: 0, wired: 0, compressed: 0, physical: 0)) == nil)
    }

    /// With inactive memory counted as free, only the active part of App is in the stack.
    @Test func inactiveMemoryCountedAsFreeLeavesTheStack() throws {
        let usage = memoryUsage(
            from: fixtureStatistics(activePages: 131_072), physicalBytes: fixturePhysicalBytes,
            countsInactiveAsFree: true)
        #expect(usage.appBytes == 4 * gib)
        #expect(usage.usedAppBytes == 2 * gib)
        let shares = try #require(MemoryShares(usage))
        #expect(Formatters.percent(Double(shares.used) / 100) == Formatters.percent(usage.usedFraction))
    }

    // MARK: - Graph

    @Test func theTopOfTheStackIsTheMenuBarsNumber() async throws {
        let model = MemoryModel(
            reader: FakeMemoryReader([.success(memorySnapshot(at: 0)), .success(memorySnapshot(at: 2))]))
        await model.sample()
        await model.sample()
        let used = try #require(MemoryMonitor.menuBarReading(model).fraction)
        let series = MemoryGraphTile.series(for: model.usageHistory.elements)
        #expect(series.map(\.values.count) == [2, 2, 2])
        let top = try #require(HistoryChart.stackedPoints(series).filter { $0.index == 1 }.map(\.upper).max())
        #expect(abs(top - used) < 1e-9)
    }

    @Test func bandsFollowTheBreakdownsOrderColoursAndNames() {
        let red = RGBAColor(red: 1, green: 0, blue: 0)
        let palette = DropdownPalette(overrides: ["wired": red])
        let series = MemoryGraphTile.series(for: [fixtureUsage], palette: palette)
        let segments = MemoryBreakdownTile.segments(for: fixtureUsage, palette: palette)
        #expect(series.map(\.id) == segments.map(\.id))
        #expect(series.map(\.color) == segments.map(\.color))
        let names = series.compactMap(\.label).map { String(localized: $0) }
        #expect(names == ["App", "Wired", "Compressed"])
    }

    // MARK: - Legend

    @Test func legendShowsEachPartThenNothingOrADash() {
        func values(_ usage: MemoryUsage?, _ state: LoadState) -> [String] {
            MemoryGraphTile.partItems(for: usage.flatMap(MemoryShares.init), loadState: state).map(\.value)
        }
        #expect(values(fixtureUsage, .ready) == [0.25, 0.13, 0.06].map { Formatters.percent($0) })
        #expect(values(nil, .loading) == ["", "", ""])
        #expect(values(nil, .unavailable) == ["—", "—", "—"])
    }

    /// With Free on the same row the names were cut to "Wir…" and "Co…".
    @Test func legendFitsTheDropdownAtItsWidest() {
        let widest = MemoryShares(usage(app: 60 * gib, wired: 20 * gib, compressed: 20 * gib, physical: 100 * gib))
        let row = LegendRow(items: MemoryGraphTile.partItems(for: widest, loadState: .ready))
        // The dropdown less its insets and the tile's padding.
        let available = DropdownContainer<EmptyView, EmptyView>.width - 2 * 10 - 2 * 11
        #expect(NSHostingView(rootView: row.fixedSize()).fittingSize.width <= available)
    }

    @Test func pressureIsAWordNotAPercentage() {
        let levels: [MemoryPressure?] = [.normal, .warning, .critical, nil]
        #expect(
            levels.map(MemoryGraphTile.pressureText)
                == ["Pressure: Normal", "Pressure: Warning", "Pressure: Critical", "Pressure: —"])
    }

    @Test func onlyWarningAndCriticalPressureStandOut() {
        #expect(MemoryPressure.normal.alertColor == nil)
        #expect(MemoryPressure.warning.alertColor == Color.yellow)
        #expect(MemoryPressure.critical.alertColor == Color.red)
    }

    @Test func everyStateRenders() {
        let used = [fixtureUsage, fixtureUsage]
        let tiles = [
            MemoryGraphTile(usage: fixtureUsage, pressure: .normal, history: used, loadState: .ready),
            MemoryGraphTile(usage: fixtureUsage, pressure: .critical, history: used, loadState: .ready),
            MemoryGraphTile(usage: nil, pressure: nil, history: [], loadState: .loading),
            MemoryGraphTile(usage: nil, pressure: nil, history: [], loadState: .unavailable),
        ]
        let heights = tiles.map { NSHostingView(rootView: $0.frame(width: 300)).fittingSize.height }
        // The dropdown doesn't jump when readings arrive or pressure rises.
        #expect(Set(heights).count == 1)
    }
}
