import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import MemoryFeature

@Suite @MainActor struct MemoryDetailViewTests {
    private let fixtureUsage = memoryUsage(from: fixtureStatistics(), physicalBytes: fixturePhysicalBytes)

    @Test func headerContextSaysUsedOfTotal() {
        let used = Formatters.bytes(7 << 30, style: .memory)
        let total = Formatters.bytes(16 << 30, style: .memory)
        #expect(MemoryDetailView.context(for: fixtureUsage) == "\(used) of \(total) used")
    }

    @Test func visibleTilesFollowThePreferences() {
        #expect(MemoryDetailView.visibleTiles(topProcessCount: 5) == [.used, .breakdown, .pages, .processes])
        #expect(MemoryDetailView.visibleTiles(topProcessCount: 0) == [.used, .breakdown, .pages])
    }

    @Test func defaultSectionsAreTodaysTilesInTodaysOrder() {
        #expect(MemoryDropdown.sections.map(\.id) == ["pressure", "breakdown", "pages", "processes", "apps"])
        #expect(
            MemoryDetailView.visibleTiles(
                topProcessCount: 5, hasApps: true, order: MemoryDropdown.sections.map(\.id))
                == [.used, .breakdown, .pages, .processes, .apps])
    }

    @Test func hiddenSectionsAreLeftOutAndOrderIsKept() {
        #expect(
            MemoryDetailView.visibleTiles(topProcessCount: 5, hasApps: false, order: ["apps", "pages", "pressure"])
                == [.pages, .used])
    }

    /// Users asked why Memory said 64% in the menu bar and another percentage in the dropdown.
    @Test func theGraphEndsAtTheNumberInTheHeaderAndMenuBar() async throws {
        let model = MemoryModel(
            reader: FakeMemoryReader([.success(memorySnapshot(at: 0)), .success(memorySnapshot(at: 2))]))
        await model.sample()
        await model.sample()
        let used = try #require(model.displayedUsage?.usedFraction)
        #expect(model.history.elements.last == used)
        #expect(MemoryMonitor.menuBarReading(model).fraction == used)
    }

    @Test func pressureIsAWordNotAPercentage() {
        let levels: [MemoryPressure?] = [.normal, .warning, .critical, nil]
        #expect(
            levels.map(MemoryUsedTile.qualifier(for:))
                == ["Pressure: Normal", "Pressure: Warning", "Pressure: Critical", "Pressure: —"])
    }

    /// The graph's section and colour keep their saved ids, so a changed layout or colour survives.
    @Test func theGraphKeepsItsSavedIDs() {
        #expect(MemoryDetailView.TileKind.used.rawValue == "pressure")
        #expect(MemoryDropdown.used.id == "pressure")
    }

    @Test func breakdownTakesTheUsersColours() {
        let red = RGBAColor(red: 1, green: 0, blue: 0)
        let segments = MemoryBreakdownTile.segments(
            for: fixtureUsage, palette: DropdownPalette(overrides: ["wired": red]))
        #expect(segments.map { $0.color.rgbaColor == red } == [false, true, false])
    }

    @Test func breakdownSegmentsArePhysicalFractionsInOrder() {
        let segments = MemoryBreakdownTile.segments(for: fixtureUsage)
        #expect(segments.map(\.id) == ["app", "wired", "compressed"])
        #expect(segments.map(\.fraction) == [0.25, 0.125, 0.0625])
        #expect(segments.map(\.color) == [GaugeColor.memoryApp, GaugeColor.memoryWired, GaugeColor.memoryCompressed])
    }

    @Test func breakdownSegmentsScaleDownWhenOverfull() {
        let overfull = memoryUsage(
            from: fixtureStatistics(wiredPages: 1_048_576, compressorPages: 524_288),
            physicalBytes: fixturePhysicalBytes)
        let segments = MemoryBreakdownTile.segments(for: overfull)
        let sum = segments.map(\.fraction).reduce(0, +)
        #expect(abs(sum - 1) < 1e-9)
        // App 4 GiB, Wired 16 GiB, Compressed 8 GiB keep their 1 : 4 : 2 ratios.
        let fractions = segments.map(\.fraction)
        #expect(abs(fractions[1] / fractions[0] - 4) < 1e-9)
        #expect(abs(fractions[2] / fractions[0] - 2) < 1e-9)
    }

    @Test func breakdownSegmentsAreEmptyForZeroPhysical() {
        let usage = memoryUsage(from: fixtureStatistics(), physicalBytes: 0)
        #expect(MemoryBreakdownTile.segments(for: usage).isEmpty)
    }

    @Test func pressureTitleAndColourFollowTheLevel() {
        let levels: [MemoryPressure] = [.normal, .warning, .critical]
        #expect(levels.map { String(localized: $0.title) } == ["Normal", "Warning", "Critical"])
        #expect(levels.map(\.color) == [GaugeColor.memoryUsed, .yellow, .red])
    }

    @Test func swapTextShowsDashWhenUnknown() {
        #expect(MemoryBreakdownTile.swapText(nil) == "—")
        #expect(
            MemoryBreakdownTile.swapText(SwapUsage(totalBytes: 0, usedBytes: 0))
                == Formatters.bytes(0, style: .memory))
    }

    @Test func processesQualifierNamesTheUnit() {
        #expect(MemoryProcessesTile.qualifier(for: .footprint) == "Memory")
        #expect(MemoryProcessesTile.qualifier(for: .resident) == "Real Memory")
    }

    @Test func pageRatesReadPerSecond() {
        #expect(MemoryPagesTile.rateText(30.4) == "\(30.formatted())/s")
        #expect(MemoryPagesTile.rateText(nil) == "—")
    }
}
