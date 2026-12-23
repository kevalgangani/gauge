import CoreGraphics
import GaugeCore
import GaugeUI
import SystemKit
import Testing

@testable import CPUFeature

@Suite @MainActor struct CPUDetailViewTests {
    /// The GPU is its own module now; CPU keeps the section's saved id for the line about it.
    @Test func theGPUSectionPointsAtTheGPUModule() {
        let monitor = CPUMonitor(reader: FakeCPUReader([]))
        #expect(monitor.relatedModules == [RelatedModule(sectionID: "gpu", featureID: "gpu")])
        #expect(monitor.menuBarItems.map(\.id) == ["cpu", "cpu.load"])
    }

    @Test func headerContextNamesTheChipAndCoreCount() {
        let topology = CPUTopology(chipName: "Apple M4 Max", performanceCores: 10, efficiencyCores: 4)
        #expect(CPUDetailView.context(for: topology) == "Apple M4 Max · 14 cores")
        let single = CPUTopology(chipName: "Apple Silicon", performanceCores: 1, efficiencyCores: 0)
        #expect(CPUDetailView.context(for: single) == "Apple Silicon · 1 core")
    }

    @Test func visibleTilesFollowThePreferences() {
        #expect(
            CPUDetailView.visibleTiles(showCores: true, topProcessCount: 5) == [
                .history, .loadAverage, .cores, .processes,
            ])
        #expect(
            CPUDetailView.visibleTiles(showCores: false, topProcessCount: 3) == [.history, .loadAverage, .processes])
        #expect(CPUDetailView.visibleTiles(showCores: true, topProcessCount: 0) == [.history, .loadAverage, .cores])
        #expect(CPUDetailView.visibleTiles(showCores: false, topProcessCount: 0) == [.history, .loadAverage])
    }

    @Test func defaultSectionsAreTodaysTilesInTodaysOrder() {
        #expect(CPUDropdown.sections.map(\.id) == ["graph", "gpu", "loadAverage", "cores", "processes", "apps"])
        let order = DropdownLayout.visibleIDs(
            DropdownLayout.merge(order: nil, hidden: [], sections: CPUDropdown.sections.map(\.layoutDefault)))
        #expect(
            CPUDetailView.visibleTiles(showCores: true, topProcessCount: 5, hasApps: true, order: order)
                == [.history, .loadAverage, .cores, .processes, .apps])
    }

    /// The Combined dropdown's block is the first section shown by the user's layout, skipping
    /// one hidden or not on this Mac.
    @Test func theCombinedSummaryIsTheFirstShownSection() {
        let tiles = CPUDetailView.visibleTiles(
            showCores: true, topProcessCount: 5, order: ["gpu", "cores", "graph"])
        #expect(DropdownSummary.tiles(tiles, isSummary: true) == [.cores])
        #expect(DropdownSummary.tiles(tiles, isSummary: false) == [.cores, .history])
    }

    @Test func hiddenSectionsAreLeftOutAndOrderIsKept() {
        let tiles = CPUDetailView.visibleTiles(
            showCores: true, topProcessCount: 5, hasApps: true,
            order: ["processes", "graph", "apps", "loadAverage"])
        #expect(tiles == [.processes, .history, .apps, .loadAverage])
    }

    @Test func conditionallyAbsentTilesStayAbsentWhateverTheLayout() {
        let tiles = CPUDetailView.visibleTiles(
            showCores: false, topProcessCount: 0, hasApps: false,
            order: CPUDropdown.sections.map(\.id))
        #expect(tiles == [.history, .loadAverage])
    }

    @Test func coresQualifierCountsEachGroup() {
        let grouped = CPUTopology(chipName: "Apple M4 Max", performanceCores: 10, efficiencyCores: 4)
        #expect(CPUCoresTile.qualifier(for: grouped) == "10 Performance · 4 Efficiency")
        let ungrouped = CPUTopology(chipName: "VM", performanceCores: 8, efficiencyCores: 0)
        #expect(CPUCoresTile.qualifier(for: ungrouped) == nil)
    }

    @Test func coreBarFramesFillTheirSlotsFromTheBottom() {
        let bar = CPUCoreBar(id: 0, kind: .performance, number: 2, fraction: 0.5, slot: 1)
        let frame = CPUCoresTile.frame(of: bar, slotCount: 4, in: CGSize(width: 100, height: 40))
        #expect(abs(frame.minX - 28) < 0.001)
        #expect(abs(frame.width - 19) < 0.001)
        #expect(frame.maxY == 40)
        #expect(frame.height == 20)
        let idle = CPUCoreBar(id: 1, kind: .performance, number: 1, fraction: 0, slot: 0)
        let idleFrame = CPUCoresTile.frame(of: idle, slotCount: 4, in: CGSize(width: 100, height: 40))
        #expect(abs(idleFrame.height - 1.2) < 0.001)
    }

    @Test func loadingSpinnerReservesAboutThreeRows() {
        let rows = Double(CPUProcessesTile.loadingRowCount)
        #expect(abs(Double(CPUProcessesTile.loadingHeight) - (rows * 18 + (rows - 1) * 8)) < 0.001)
    }

    @Test func processesQualifierNamesTheUnit() {
        #expect(CPUProcessesTile.qualifier == "% CPU")
    }
}
