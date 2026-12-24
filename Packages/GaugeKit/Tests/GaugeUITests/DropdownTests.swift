import AppKit
import GaugeTestSupport
import SwiftUI
import SystemKit
import Testing

@testable import GaugeUI

@Suite struct DropdownTests {
    @Test func stackedPointsAccumulateAndAlignNewest() {
        let user = ChartSeries(id: "user", color: .blue, values: [0.1, 0.2, 0.3])
        let sys = ChartSeries(id: "system", color: .red, values: [0.05, 0.1])
        let pts = HistoryChart.stackedPoints([user, sys])
        let last = pts.filter { $0.index == 2 }
        #expect(last.map(\.upper) == [0.3, 0.4])  // user, then system stacked on it
        #expect(pts.filter { $0.series == "system" }.map(\.index) == [1, 2])
    }

    @Test func stackedPointsLowerIsPreviousUpper() {
        let a = ChartSeries(id: "a", color: .blue, values: [1, 2])
        let b = ChartSeries(id: "b", color: .red, values: [3, 4])
        let pts = HistoryChart.stackedPoints([a, b])
        #expect(
            pts == [
                StackedPoint(series: "a", index: 0, lower: 0, upper: 1),
                StackedPoint(series: "a", index: 1, lower: 0, upper: 2),
                StackedPoint(series: "b", index: 0, lower: 1, upper: 4),
                StackedPoint(series: "b", index: 1, lower: 2, upper: 6),
            ])
    }

    @Test func stackedPointsHandleEmptyInput() {
        #expect(HistoryChart.stackedPoints([]).isEmpty)
        #expect(HistoryChart.stackedPoints([ChartSeries(id: "a", color: .blue, values: [])]).isEmpty)
    }

    @Test func stackedPointsSkipNonFiniteSamples() {
        let a = ChartSeries(id: "a", color: .blue, values: [1, .nan, 2])
        let b = ChartSeries(id: "b", color: .red, values: [1, 1, .infinity])
        let pts = HistoryChart.stackedPoints([a, b])
        #expect(pts.filter { $0.series == "a" }.map(\.index) == [0, 2])
        #expect(pts.filter { $0.series == "b" }.map(\.upper) == [2, 1])
    }

    @Test func overlaidPointsStartAtBaselineAndAlignNewest() {
        let a = ChartSeries(id: "a", color: .blue, values: [0.1, 0.2, 0.3])
        let b = ChartSeries(id: "b", color: .red, values: [0.5, .nan])
        #expect(
            HistoryChart.overlaidPoints([a, b], baseline: 0) == [
                StackedPoint(series: "a", index: 0, lower: 0, upper: 0.1),
                StackedPoint(series: "a", index: 1, lower: 0, upper: 0.2),
                StackedPoint(series: "a", index: 2, lower: 0, upper: 0.3),
                StackedPoint(series: "b", index: 1, lower: 0, upper: 0.5),
            ])
    }

    @Test func accessibilitySummaryUsesLatestRawValuePerSeries() {
        let user = ChartSeries(id: "user", color: .blue, label: "User", values: [0.1, 0.27, .nan])
        let system = ChartSeries(id: "system", color: .red, values: [0.11])
        let empty = ChartSeries(id: "idle", color: .gray, label: "Idle", values: [.nan])
        let summary = HistoryChart.accessibilitySummary([user, system, empty]) { "v\($0)" }
        #expect(summary == ["User: v0.27", "v0.11"])
    }

    @Test func mirroredValuesNegate() { #expect(MirroredChart.mirroredValues([1, 0, 2]) == [-1, 0, -2]) }

    @Test func mirroredPlottedValuesClampToPeak() {
        let plotted = MirroredChart.plottedValues([-1, 0.5, 3], peak: 2)
        #expect(plotted == [0, 0.5, 2])
        #expect(MirroredChart.plottedValues([.nan], peak: 2).first?.isNaN == true)
        #expect(MirroredChart.scale(peak: 0) == 1)
        #expect(MirroredChart.scale(peak: 5) == 5)
    }

    @Test func containerHeightCap() {
        typealias Container = DropdownContainer<EmptyView, EmptyView>
        #expect(Container.maxHeight(forVisibleHeight: 1000) == 964)
        #expect(Container.maxHeight(forVisibleHeight: 150) == 200)
    }
}

@Suite @MainActor struct DropdownContainerLayoutTests {
    private func fittingHeight(tiles: Int, maxHeight: CGFloat) -> CGFloat {
        let view = DropdownContainer(maxHeight: maxHeight) {
            Text(verbatim: "Header").frame(height: 30)
        } content: {
            ForEach(0..<tiles, id: \.self) { _ in Color.clear.frame(height: 50) }
        }
        return NSHostingView(rootView: view).fittingSize.height
    }

    @Test func shortContentKeepsItsOwnHeightOnTheFirstPass() {
        let height = fittingHeight(tiles: 2, maxHeight: 600)
        #expect(height < 300)
        #expect(height > 100)
    }

    @Test func tallContentIsCappedOnTheFirstPass() {
        #expect(fittingHeight(tiles: 40, maxHeight: 300) == 300)
    }

    @Test func nilMaxHeightUsesTheInjectedVisibleHeight() {
        let view = DropdownContainer(maxHeight: nil) {
            Text(verbatim: "Header").frame(height: 30)
        } content: {
            ForEach(0..<40, id: \.self) { _ in Color.clear.frame(height: 50) }
        }
        .environment(\.dropdownVisibleHeight, 400)
        let expected = DropdownContainer<EmptyView, EmptyView>.maxHeight(forVisibleHeight: 400)
        #expect(NSHostingView(rootView: view).fittingSize.height == expected)
    }

    @Test func widthIsFixed() {
        let view = DropdownContainer(maxHeight: 300) {
            EmptyView()
        } content: {
            EmptyView()
        }
        #expect(NSHostingView(rootView: view).fittingSize.width == 320)
    }
}

@Suite(.survivesRunLoopStops) @MainActor struct DropdownHeaderTests {
    private let header = DropdownHeader(title: "CPU")

    private func fittingHeight(_ view: some View) -> CGFloat {
        NSHostingView(rootView: view.frame(width: 292)).fittingSize.height
    }

    @Test func namesThePauseUnderTheTitle() {
        #expect(fittingHeight(header.environment(\.isMonitoringPaused, true)) > fittingHeight(header))
    }

    /// The buttons appear only with something to do, and the title doesn't move when they do.
    @Test(arguments: [false, true], [false, true])
    func theTitleStaysCentredWithAndWithoutButtons(hasCommand: Bool, hasSettings: Bool) throws {
        let command = DropdownMenuItem(id: "monitor", title: "Open Activity Monitor") {}
        let openSettings: @MainActor () -> Void = {}
        let view = header.environment(\.dropdownCommand, hasCommand ? command : nil)
            .environment(\.openModuleSettings, hasSettings ? openSettings : nil)
        let image = try #require(ViewRenderer.image(of: view, width: 292, isDark: false))
        #expect(image.size.height == 26)
        let title = try #require(image.drawnColumns(in: 60...232))
        #expect(abs((title.lowerBound + title.upperBound) / 2 - 146) <= 1)
        #expect((image.drawnColumns(in: 0...59) != nil) == hasCommand)
        #expect((image.drawnColumns(in: 233...291) != nil) == hasSettings)
    }

    /// In line with the sections below, 14 points from the dropdown's edge, however wide the symbol is.
    /// Within a point: symbols of one size have slightly different margins of their own.
    @Test(
        arguments: ["chart.bar", "gauge.disk", "wifi", "bolt", "headphones", "speaker.wave.2", "chevron.backward"],
        [LayoutDirection.leftToRight, .rightToLeft])
    func theLeftSymbolStartsWhereTheSectionsDo(symbolName: String, direction: LayoutDirection) throws {
        let command = DropdownMenuItem(id: "command", title: "Open", symbolName: symbolName) {}
        let view = header.environment(\.dropdownCommand, command)
            .padding(.horizontal, DropdownContainer<EmptyView, EmptyView>.inset)
            .environment(\.layoutDirection, direction)
        let image = try #require(ViewRenderer.image(of: view, width: 320, isDark: false))
        if direction == .leftToRight {
            let symbol = try #require(image.drawnColumns(in: 0...60, above: 0.2))
            #expect((13...14).contains(symbol.lowerBound), "\(symbol)")
        } else {
            let symbol = try #require(image.drawnColumns(in: 260...319, above: 0.2))
            #expect((305...306).contains(symbol.upperBound), "\(symbol)")
        }
    }

    /// A module opened from the Combined dropdown leads back to it, beside its own command.
    @Test(arguments: [false, true])
    func aWayBackLeavesTheTitleCentred(hasCommand: Bool) throws {
        let command = DropdownMenuItem(id: "monitor", title: "Open Activity Monitor") {}
        let openSettings: @MainActor () -> Void = {}
        let view = header.environment(\.dropdownCommand, hasCommand ? command : nil)
            .environment(\.dropdownBack, .back(to: "Combined") {})
            .environment(\.openModuleSettings, openSettings)
        let image = try #require(ViewRenderer.image(of: view, width: 292, isDark: false))
        #expect(image.size.height == 26)
        let title = try #require(image.drawnColumns(in: 60...232))
        #expect(abs((title.lowerBound + title.upperBound) / 2 - 146) <= 1)
        // Two squares of 26 points, which reach 6 points into the dropdown's inset.
        #expect(image.drawnColumns(in: 0...19) != nil)
        #expect((image.drawnColumns(in: 20...45) != nil) == hasCommand)
        #expect(image.drawnColumns(in: 272...291) != nil)
    }

    @Test func theWayBackSaysWhereItLeads() async throws {
        var count = 0
        let command = DropdownMenuItem(id: "monitor", title: "Open Activity Monitor") {}
        let tree = HostedView(
            header.environment(\.dropdownCommand, command)
                .environment(\.dropdownBack, .back(to: "Combined") { count += 1 }))
        let elements = try await tree.elements()
        #expect(elements.map(\.label) == ["Back to Combined", "Open Activity Monitor", "CPU"])
        elements[0].press()
        #expect(count == 1)
        #expect(DropdownMenuItem.back(to: "Combined") {}.shortcut == KeyboardShortcut("["))
    }

    @Test func aCommandHasASymbol() {
        #expect(DropdownMenuItem(id: "a", title: "Open") {}.symbolName == "arrow.up.forward.app")
        let disk = DropdownMenuItem.openApplication(
            id: "b", title: "Open Disk Utility", symbolName: "internaldrive", bundleIdentifier: "com.apple.DiskUtility")
        #expect(disk.symbolName == "internaldrive")
    }
}

@Suite @MainActor struct TileTests {
    private func image(_ tile: some View, isSummary: Bool = false) throws -> NSBitmapImageRep {
        let view = DropdownContainer(maxHeight: 600) {
            EmptyView()
        } content: {
            tile
        }
        .environment(\.isDropdownSummary, isSummary)
        return try #require(ViewRenderer.image(of: view, width: 320, isDark: false))
    }

    private var empty: some View { Tile(title: nil) { Color.clear.frame(height: 20) } }

    @Test func aHairlineRunsFromEdgeToEdgeAndThereIsNoCard() throws {
        // The first of the two carries on from the header, so it has no hairline of its own.
        let image = try image(
            VStack(spacing: 0) {
                empty
                empty
            })
        let columns = try #require(image.drawnColumns(in: 0...319))
        #expect(columns == 0...319)
        let rows = try #require(image.drawnRows())
        #expect(rows.upperBound - rows.lowerBound <= 1)
    }

    @Test func aSummaryHasNoHairline() throws {
        #expect(try image(empty, isSummary: true).drawnRows() == nil)
    }

    @Test func theAccessorySitsAtTheRightEdge() throws {
        let tile = Tile(title: nil) {
            Color.red.frame(width: 30, height: 10)
        } content: {
            Color.clear.frame(height: 20)
        }
        let columns = try #require(try image(tile, isSummary: true).drawnColumns(in: 0...319))
        #expect(columns == 290...319)
    }

    @Test func aTileWithoutATitleHasNoTitleRow() throws {
        let titled = Tile(title: "Cores", qualifier: "14") { Color.clear.frame(height: 20) }
        #expect(try image(titled).size.height > image(empty).size.height)
    }
}

@Suite @MainActor struct ProcessIconCacheTests {
    private func process(_ pid: Int32) -> ProcessSubject.RowID { .process(pid: pid, startedAt: 1) }

    @Test func iconIsCachedPerProcess() {
        let cache = ProcessIconCache()
        let first = cache.icon(for: process(999_999))
        #expect(cache.icon(for: process(999_999)) === first)
        #expect(cache.count == 1)
    }

    @Test func unknownProcessesShareOneGenericIcon() {
        let cache = ProcessIconCache()
        #expect(cache.icon(for: process(999_998)) === cache.icon(for: process(999_999)))
    }

    @Test func anAppHasItsBundlesIcon() {
        let cache = ProcessIconCache()
        let finder = ProcessSubject.RowID.app(path: ProcessAction.finderPath)
        #expect(cache.icon(for: finder) !== cache.icon(for: process(999_999)))
        #expect(cache.icon(for: finder) === cache.icon(for: finder))
    }

    @Test func aProcessNumberAloneFindsARunningAppsIcon() throws {
        let cache = ProcessIconCache()
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
        let finder = try #require(running.first).processIdentifier
        #expect(cache.icon(for: finder) !== cache.icon(for: Int32(999_999)))
        #expect(cache.icon(for: finder) === cache.icon(for: finder))
    }

    @Test func cacheEmptiesWhenItReachesItsLimit() {
        let cache = ProcessIconCache(limit: 3)
        for pid in Int32(999_990)...999_992 { _ = cache.icon(for: process(pid)) }
        #expect(cache.count == 3)
        _ = cache.icon(for: process(999_993))
        #expect(cache.count == 1)
    }

    @Test func retainDropsRowsNotInTheLatestList() {
        let cache = ProcessIconCache()
        for pid in [1, 999_998, 999_999] as [Int32] { _ = cache.icon(for: process(pid)) }
        cache.retain([process(1), process(999_999)])
        #expect(cache.count == 2)
        // The same pid, given to another process.
        cache.retain([.process(pid: 1, startedAt: 2)])
        #expect(cache.count == 0)
    }
}
