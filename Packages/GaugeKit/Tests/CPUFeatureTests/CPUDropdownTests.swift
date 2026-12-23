import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing
import os

@testable import CPUFeature

/// Pins what the dropdown shows, read as VoiceOver reads it from the drawn view.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct CPUDropdownTests {
    private static let gpuLine = "GPU, 17%"

    private func spoken(_ view: some View) async throws -> [String] {
        try await HostedView(view).elements().map(\.spoken)
    }

    /// What follows the element `first` in `all`, up to the one before `last`.
    private func part(_ all: [String], from first: String, to last: String) throws -> [String] {
        let start = try #require(all.firstIndex(of: first), "\(first) is missing in \(all)")
        let end = try #require(all[start...].firstIndex(of: last), "\(last) is missing in \(all)")
        return Array(all[start..<end])
    }

    // MARK: Sections

    @Test func theSectionsAreTheDesigns() {
        #expect(
            CPUDropdown.sections.map(\.id) == [
                "overview", "graph", "gpu", "cores", "loadAverage", "processes", "apps",
            ])
        #expect(
            CPUDropdown.sections.dropLast().map { String(localized: $0.title) } == [
                "Overview", "Usage history", "GPU", "Cores", "Load average", "Top processes",
            ])
        #expect(CPUDropdown.sections.allSatisfy { $0.isShownByDefault })
    }

    @Test func everySectionIsDrawnInItsPlace() async throws {
        let all = try await spoken(await SampleCPU().sampled().dropdown())
        let places = ["CPU", "CPU load, 24%", "Usage history", Self.gpuLine, "Cores", "Load average", "Top processes"]
            .map { all.firstIndex(of: $0) }
        #expect(!places.contains(nil), "\(all)")
        #expect(places.compactMap(\.self) == places.compactMap(\.self).sorted())
    }

    /// Someone who arranged the sections in 1.7.0 keeps their order; the ring comes on top.
    @Test func anOrderSavedBy170IsKept() async throws {
        let cpu = SampleCPU(saved: [
            "dropdown.cpu.sections": ["processes", "graph", "gpu", "loadAverage", "cores", "apps"],
            "dropdown.cpu.hidden": ["loadAverage"],
        ])
        #expect(cpu.customization?.visibleSectionIDs == ["overview", "processes", "graph", "gpu", "cores", "apps"])
        let all = try await spoken(await cpu.sampled().dropdown())
        #expect(!all.contains("Load average"))
        let places = ["CPU load, 24%", "Top processes", "Usage history", "Cores"].map { all.firstIndex(of: $0) ?? -1 }
        #expect(places == places.sorted() && places[0] >= 0)
    }

    /// 1.7.0 had two switches for the cores, "Show cores" and the section's own; they showed only with
    /// both on. Now there is one.
    @Test(arguments: [true, false, nil], [["graph"], ["graph", "cores"], nil])
    func theCoresShowOnlyIfTheyDidIn170(showCores: Bool?, hidden: [String]?) async throws {
        var saved: [String: Any] = [:]
        saved["cpu.showCores"] = showCores
        if let hidden {
            saved["dropdown.cpu.hidden"] = hidden
            saved["dropdown.cpu.sections"] = ["loadAverage", "cores", "graph", "gpu", "processes", "apps"]
        }
        let cpu = SampleCPU(saved: saved)
        let didShow = showCores ?? true && !(hidden ?? []).contains("cores")
        let all = try await spoken(await cpu.sampled().dropdown())
        #expect(all.contains("Cores") == didShow)
        // Nothing else comes or goes with them.
        #expect(all.contains("Usage history") == (hidden == nil))
        #expect(all.contains("Load average") && all.contains("Top processes"))
        // The switch of the section brings them back.
        cpu.customization?.setShown(true, sectionID: "cores")
        #expect(try await spoken(cpu.dropdown()).contains("Cores"))
    }

    @Test func withoutAGPUModuleThereIsNoLineAboutIt() async throws {
        let cpu = await SampleCPU().sampled()
        #expect(try await !spoken(cpu.dropdown(gpu: nil)).contains { $0.hasPrefix("GPU") })
        // Nor an empty block in Combined, where only the first section shows.
        cpu.customization?.setOrder(["gpu", "overview"])
        let summary = cpu.dropdown(gpu: nil).environment(\.isDropdownSummary, true)
        #expect(try await spoken(summary).first == "CPU load, 24%")
    }

    @Test func theGPULineOpensTheGPU() async throws {
        final class Box { var opened: [FeatureID] = [] }
        let box = Box()
        let cpu = await SampleCPU().sampled()
        #expect(cpu.monitor.relatedModules == [RelatedModule(sectionID: "gpu", featureID: "gpu")])
        let view = HostedView(cpu.dropdown { box.opened.append($0) })
        try #require(try await view.element("GPU")).press()
        #expect(box.opened == ["gpu"])
    }

    // MARK: Overview

    @Test func theOverviewHasTheLoadTheUptimeAndTheChip() async throws {
        let all = try await spoken(await SampleCPU().sampled().dropdown())
        #expect(
            try part(all, from: "CPU load, 24%", to: "Usage history") == [
                "CPU load, 24%", "1 min load, 2.07", "Uptime, 4 days, 18 hr", "Apple M4 Max, 14 cores",
            ])
    }

    /// The first segment is the efficiency cores', all of it in use, the second the idle others'.
    @Test func theRingIsDrawnWithTheCoreGroups() async throws {
        let cores = (0..<14).map { CPUTicks(user: $0 < 4 ? 100 : 0, system: 0, idle: $0 < 4 ? 0 : 100, nice: 0) }
        let zero = cores.map { _ in CPUTicks(user: 0, system: 0, idle: 0, nice: 0) }
        let start = ContinuousClock.now
        let results = [zero, cores].enumerated().map { index, cores in
            Result<CPUSnapshot, any Error>.success(
                CPUSnapshot(cores: cores, processes: [], timestamp: start + .seconds(index)))
        }
        let cpu = await SampleCPU(results: results).sampled()
        let ring = CPURing(model: cpu.monitor.model)
        let image = try #require(ViewRenderer.image(of: ring, width: 92, height: 92, isDark: false))
        // Near the outer edge, halfway along the first segment and halfway along the second.
        func color(at turn: Double) throws -> NSColor {
            let angle = (turn - 0.25) * 2 * .pi
            return try #require(image.color(x: 46 + 42 * cos(angle), y: 46 + 42 * sin(angle)))
        }
        let (busy, idle) = (try color(at: 2.0 / 14), try color(at: 9.0 / 14))
        #expect(busy.alphaComponent > 0.95 && busy.greenComponent > 0.65)
        #expect(idle.alphaComponent > 0.1 && idle.alphaComponent < 0.5)
        #expect(idle.blueComponent > idle.redComponent + 0.5 && idle.greenComponent < 0.62)
    }

    /// The ring doesn't tell the system's share from the user's. Without the graph and its legend they
    /// stand under it, but not in Combined, which has no room for them.
    @Test func withoutTheUsageHistoryTheSharesAreUnderTheRing() async throws {
        let cpu = await SampleCPU(saved: [
            "dropdown.cpu.sections": ["graph", "gpu", "loadAverage", "cores", "processes", "apps"],
            "dropdown.cpu.hidden": ["graph"],
        ]).sampled()
        #expect(
            try part(await spoken(cpu.dropdown()), from: "Apple M4 Max, 14 cores", to: Self.gpuLine) == [
                "Apple M4 Max, 14 cores", "System, 8%", "User, 16%", "Idle, 76%",
            ])
        #expect(try await !spoken(cpu.monitor.combinedSummary).contains("System, 8%"))
    }

    // MARK: Usage history

    @Test func theUsageHistoryHasTheSystemsAndTheUsersShare() async throws {
        let all = try await spoken(await SampleCPU().sampled().dropdown())
        #expect(
            try part(all, from: "Usage history", to: Self.gpuLine) == [
                "Usage history", "Time range, Last 10 min", "CPU history, User: 16%, System: 8%", "System, 8%",
                "User, 16%", "Idle, 76%",
            ])
    }

    /// So the two together show the whole load.
    @Test func theSystemsShareLiesOnTheUsers() async throws {
        let cpu = await SampleCPU(results: SampleCPU.history(of: 300)).sampled(300)
        let graph = CPUUsageSection(model: cpu.monitor.model)
        let image = try #require(ViewRenderer.image(of: graph, width: 292, isDark: false))
        /// The highest row near the graph's end where the wanted colour is drawn in full.
        func top(_ matches: (NSColor) -> Bool) -> Int? {
            (0..<Int(image.size.height)).first { row in
                (280..<290).contains { column in
                    let color = image.color(x: CGFloat(column), y: CGFloat(row))
                    return color.map { $0.alphaComponent > 0.8 && matches($0) } ?? false
                }
            }
        }
        let system = try #require(top { $0.redComponent > $0.blueComponent + 0.4 })
        let user = try #require(top { $0.blueComponent > $0.redComponent + 0.4 })
        #expect(system < user)
    }

    /// Only the total is recorded; both graphs offer the longer ranges again.
    @Test func longerRangesShowWhatIsRecorded() async throws {
        let cpu = await SampleCPU().sampled()
        let selection = HistoryRangeSelection()
        for chart in cpu.monitor.historyCharts { selection.setRange(.day, of: chart.id) }
        let asked = OSAllocatedUnfairLock(initialState: Set<String>())
        let source = DropdownHistorySource(
            feature: "cpu", charts: cpu.monitor.historyCharts, selection: selection,
            load: { keys, _ in
                asked.withLock { $0.formUnion(keys) }
                return .points([:])
            }, openWindow: {}, openSettings: {})
        let all = try await spoken(cpu.dropdown().environment(\.historySource, source))
        #expect(asked.withLock { $0 } == ["cpu.total", "cpu.load1"])
        #expect(all.filter { $0 == "Time range, Last 24 hours" }.count == 2)
        #expect(!all.contains("System, 8%") && !all.contains("5 min, 2.56"))
        #expect(all.contains { $0.hasPrefix("Total") } && all.contains { $0.hasPrefix("1 min") })
    }

    /// The colours of 1.7.0 still work, also in the recorded ranges.
    @Test func aChosenColourReachesTheGraphs() async throws {
        let cpu = await SampleCPU(results: SampleCPU.history(of: 300)).sampled(300)
        /// In how many of about 100 columns there is pink. The dot of a legend is in 3 of them, a line in
        /// many more, even where the others cover it.
        func pinkColumns() throws -> Int {
            let image = try #require(ViewRenderer.image(of: cpu.dropdown(), width: 320, isDark: false))
            return stride(from: 14, to: 306, by: 3).filter { column in
                image.colors(columns: column..<(column + 1)).contains { color in
                    guard let color, color.alphaComponent > 0.6 else { return false }
                    return color.redComponent > 0.8 && color.greenComponent < 0.3 && color.blueComponent > 0.8
                }
            }.count
        }
        #expect(CPUDropdown.colorWells.map(\.id) == ["system", "user", "load1", "load5", "load15", "sectionTitles"])
        #expect(try pinkColumns() == 0)
        for well in ["system", "user", "load1", "load5", "load15"] {
            cpu.defaults.set("#FF00FFFF", forKey: "dropdown.cpu.color.\(well)")
            cpu.customization?.reload()
            #expect(try pinkColumns() > 15, "\(well)")
            cpu.customization?.setColor(nil, wellID: well)
        }
        #expect(cpu.monitor.historyCharts.flatMap(\.lines).map(\.wellID) == ["user", "load1"])
    }

    // MARK: Load average

    @Test func theLoadAverageHasItsThreeLines() async throws {
        let all = try await spoken(await SampleCPU().sampled().dropdown())
        #expect(
            try part(all, from: "Load average", to: "Top processes") == [
                "Load average", "Time range, Last 10 min",
                "Load average history, 1 min: 2.07, 5 min: 2.56, 15 min: 2.81",
                "1 min, 2.07", "5 min, 2.56", "15 min, 2.81",
            ])
    }

    /// The scale reaches the core count, or the highest load on the graph, not one long gone.
    @Test func theLoadGraphIsScaledToWhatItShows() {
        let loads = [20.0, 3, 4].map { LoadAverage(oneMinute: $0, fiveMinutes: 1, fifteenMinutes: 18) }
        #expect(CPULoadSection.scaleTop(of: loads, count: 3, coreCount: 14) == 20)
        #expect(CPULoadSection.scaleTop(of: loads, count: 2, coreCount: 14) == 18)
        #expect(CPULoadSection.scaleTop(of: loads, count: 2, coreCount: 24) == 24)
    }

    // MARK: Without readings

    @Test func beforeTheFirstReadingEverythingIsLoading() async throws {
        let all = try await spoken(SampleCPU().dropdown())
        #expect(all.contains("CPU load, Loading") && all.contains("1 min load, Loading"))
        // An empty graph has no data, but no value is missing.
        #expect(!all.contains { $0.contains("No data") && !$0.contains("history") }, "\(all)")
    }

    @Test func afterAFailedReadTheValuesAreMissing() async throws {
        let all = try await spoken(await SampleCPU(results: []).sampled().dropdown())
        #expect(all.contains("CPU load, No data") && all.contains("1 min load, No data"))
        #expect(all.contains("Apple M4 Max, 14 cores") && all.contains("Efficiency core 1, No data"))
        #expect(!all.contains { $0.contains("Loading") }, "\(all)")
    }

    // MARK: Combined

    /// The Combined dropdown shows the first section and reads the headline.
    @Test func combinedShowsTheRingWithTwoReadings() async throws {
        final class Box { var headline: DropdownHeadline? }
        let box = Box()
        let cpu = await SampleCPU().sampled()
        let summary = cpu.monitor.combinedSummary.onPreferenceChange(DropdownHeadlineKey.self) { headline in
            MainActor.assumeIsolated { box.headline = headline }
        }
        #expect(try await spoken(summary) == ["CPU load, 24%", "1 min load, 2.07", "Uptime, 4 days, 18 hr"])
        #expect(box.headline?.spokenText == "24%")
    }

    // MARK: Pictures

    /// cpu.png and cpu-open.png, to compare with Cpu.png and CpuOpen.png, and the states the boards
    /// don't have: before anything is changed, without the usage history, loading, unreadable, and
    /// the block in Combined.
    @Test func rendersTheDropdown() async throws {
        let cpu = await SampleCPU(results: SampleCPU.history(of: 301)).sampled(301)
        func write(_ view: some View, _ name: String, open: String? = nil) throws {
            try ViewRenderer.write(
                view.environment(\.dropdownCommand, .openActivityMonitor)
                    .environment(\.openModuleSettings) {}
                    .environment(\.dropdownVisibleHeight, 2_000)
                    .environment(\.disclosureSelection, DisclosureSelection(openID: open))
                    .background(Color(nsColor: .windowBackgroundColor)),
                named: name, width: 320)
        }
        try write(cpu.dropdown(), "cpu-ungrouped")
        try write(cpu.monitor.combinedSummary.padding(14), "cpu-combined")
        cpu.preferences.groupsCoresByKind = true
        try write(cpu.dropdown(), "cpu")
        let xcode = try #require(cpu.monitor.model.topProcesses.first).subject.disclosureID
        try write(cpu.dropdown(), "cpu-open", open: xcode)
        cpu.customization?.setShown(false, sectionID: "graph")
        try write(cpu.dropdown(), "cpu-without-history")
        try write(SampleCPU().dropdown(gpu: ""), "cpu-loading")
        try write(await SampleCPU(results: []).sampled().dropdown(gpu: "—"), "cpu-no-data")
    }
}
