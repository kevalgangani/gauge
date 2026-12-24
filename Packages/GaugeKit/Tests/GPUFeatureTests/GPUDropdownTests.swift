import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing
import os

@testable import GPUFeature

/// Pins what the dropdown shows, read as VoiceOver reads it from the drawn view.
@Suite(.serialized) @MainActor struct GPUDropdownTests {
    private func spoken(_ view: some View) async throws -> [String] {
        try await HostedView(view).elements().map(\.spoken)
    }

    /// The dropdown up to the apps row, which has this Mac's icons.
    private func spoken(_ gpu: SampleGPU) async throws -> [String] {
        let apps = String(localized: DropdownSection.apps.title)
        return Array(try await spoken(gpu.monitor.detailView).prefix { $0 != apps })
    }

    @Test func theSectionsAreTheDesigns() {
        #expect(GPUDropdown.sections.map(\.id) == ["overview", "graph", "details", "apps"])
        #expect(
            GPUDropdown.sections.dropLast().map { String(localized: $0.title) } == [
                "Overview", "Usage history", "Details",
            ])
        #expect(GPUDropdown.sections.filter { !$0.isShownByDefault }.map(\.id) == ["details"])
    }

    @Test func everySectionIsDrawnInItsPlace() async throws {
        #expect(
            try await spoken(await SampleGPU().sampled()) == [
                "GPU", "GPU load, 17%", "Renderer, 17%", "Tiler, 9%", "Apple M4 Max, 32 cores",
                "Usage history", "Time range, Last 10 min", "GPU history, Usage: 17%",
            ])
    }

    /// Until it has more to say than the overview, Details is there only for who wants it.
    @Test func detailsCanBeSwitchedOn() async throws {
        let gpu = await SampleGPU().sampled()
        gpu.customization?.setShown(true, sectionID: "details")
        #expect(try await spoken(gpu).suffix(3) == ["Details", "Renderer, 17%", "Tiler, 9%"])
    }

    /// The ring has the graph's value. Without it, the graph's legend does.
    @Test func withoutTheOverviewTheGraphHasItsLegend() async throws {
        let gpu = await SampleGPU().sampled()
        gpu.customization?.setShown(false, sectionID: "overview")
        #expect(
            try await spoken(gpu) == [
                "GPU", "Usage history", "Time range, Last 10 min", "GPU history, Usage: 17%", "Usage, 17%",
            ])
        gpu.reader.statistics = nil
        await gpu.monitor.model.sample()
        #expect(try await spoken(gpu).suffix(2) == ["GPU history, No data", "Usage, No data"])
    }

    @Test func theUsersOrderIsKept() async throws {
        let gpu = await SampleGPU(saved: [
            "dropdown.gpu.sections": ["details", "overview", "graph", "apps"], "dropdown.gpu.hidden": ["graph"],
        ]).sampled()
        #expect(
            try await spoken(gpu) == [
                "GPU", "Details", "Renderer, 17%", "Tiler, 9%", "GPU load, 17%", "Renderer, 17%", "Tiler, 9%",
                "Apple M4 Max, 32 cores",
            ])
    }

    /// One value: its segment, and the rest in the same colour dimmed. The colour chosen in 1.7.0,
    /// where the GPU was a part of CPU's dropdown, is carried over.
    @Test func theRingIsDrawnInTheChosenColour() async throws {
        let gpu = await SampleGPU(SampleGPU.busy(0.5), saved: ["dropdown.cpu.color.gpu": "#009900FF"]).sampled()
        let overview = GPUOverview(model: gpu.monitor.model)
            .environment(\.dropdownPalette, gpu.customization?.palette ?? DropdownPalette())
        let image = try #require(ViewRenderer.image(of: overview, width: 292, isDark: false))
        // The ring is 92 points wide in the middle of a column of 120, with 6 above and 15 below.
        let middle = CGPoint(x: 60, y: 6 + (image.size.height - 21) / 2)
        let used = try #require(image.color(x: middle.x + 38, y: middle.y))
        let rest = try #require(image.color(x: middle.x - 38, y: middle.y))
        #expect(used.alphaComponent > 0.95 && used.greenComponent > used.redComponent + 0.3)
        #expect(rest.alphaComponent > 0.1 && rest.alphaComponent < 0.5 && rest.greenComponent > rest.redComponent + 0.3)
        #expect(gpu.monitor.historyCharts.flatMap(\.lines).map(\.wellID) == ["gpu"])
    }

    @Test func theGraphIsDrawnInTheChosenColour() async throws {
        let gpu = await SampleGPU(saved: [
            "dropdown.gpu.color.gpu": "#009900FF", "dropdown.gpu.hidden": ["overview"],
            "dropdown.gpu.sections": ["overview", "graph"],
        ]).sampled(300)
        let image = try #require(ViewRenderer.image(of: gpu.monitor.detailView, width: 320, isDark: false))
        let isGreen = stride(from: 14, to: 306, by: 3).filter { column in
            image.colors(columns: column..<(column + 1)).contains { color in
                guard let color, color.alphaComponent > 0.6 else { return false }
                return color.greenComponent > color.redComponent + 0.4
                    && color.greenComponent > color.blueComponent + 0.4
            }
        }
        #expect(isGreen.count > 80)
    }

    @Test func longerRangesShowTheRecordedUsage() async throws {
        let gpu = await SampleGPU().sampled()
        let selection = HistoryRangeSelection()
        selection.setRange(.week, of: "cpu.gpu")
        let asked = OSAllocatedUnfairLock(initialState: Set<String>())
        let source = DropdownHistorySource(
            feature: "gpu", charts: gpu.monitor.historyCharts, selection: selection,
            load: { keys, _ in
                asked.withLock { $0.formUnion(keys) }
                return .points([:])
            }, openWindow: {}, openSettings: {})
        let all = try await spoken(gpu.monitor.detailView.environment(\.historySource, source))
        #expect(all.contains("Time range, Last 7 days") && !all.contains("GPU history, Usage: 17%"))
        #expect(asked.withLock { $0 } == ["cpu.gpu"])
    }

    // MARK: What a GPU doesn't report

    @Test func whatTheGPUDoesNotReportIsLeftOut() async throws {
        let gpu = await SampleGPU(SampleGPU.busy(0.17, renderer: nil, tiler: nil, model: nil, cores: nil)).sampled()
        #expect(
            try await spoken(gpu) == [
                "GPU", "GPU load, 17%", "Usage history", "Time range, Last 10 min", "GPU history, Usage: 17%",
            ])
        let half = await SampleGPU(SampleGPU.busy(0.17, tiler: nil)).sampled()
        half.customization?.setShown(true, sectionID: "details")
        #expect(try await spoken(half).suffix(2) == ["Details", "Renderer, 17%"])
    }

    @Test func theChipIsNamedByWhatIsKnownOfIt() async throws {
        func chip(_ model: String?, _ cores: Int?) async throws -> String? {
            let gpu = await SampleGPU(SampleGPU.busy(0.17, model: model, cores: cores)).sampled()
            return try await spoken(gpu).first { $0.contains("core") || $0.contains("M4") }
        }
        #expect(try await chip("Apple M4 Max", 1) == "Apple M4 Max, 1 core")
        #expect(try await chip(nil, 32) == "GPU, 32 cores")
        #expect(try await chip("Apple M4 Max", nil) == "GPU, Apple M4 Max")
    }

    // MARK: Without readings

    /// The launch asked the GPU once, so its rows are there at once and nothing moves when the first
    /// reading comes.
    @Test func beforeTheFirstReadingTheRowsAreThere() async throws {
        let gpu = SampleGPU()
        gpu.customization?.setShown(true, sectionID: "details")
        #expect(
            try await spoken(gpu) == [
                "GPU", "GPU load, Loading", "Renderer, Loading", "Tiler, Loading", "Apple M4 Max, 32 cores",
                "Usage history", "Time range, Last 10 min", "GPU history, No data",
                "Details", "Renderer, Loading", "Tiler, Loading",
            ])
    }

    @Test func afterAFailedReadTheValuesAreMissing() async throws {
        let gpu = await SampleGPU().sampled()
        gpu.reader.statistics = nil
        await gpu.monitor.model.sample()
        #expect(
            try await spoken(gpu).filter { $0.hasSuffix("No data") } == [
                "GPU load, No data", "Renderer, No data", "Tiler, No data", "GPU history, No data",
            ])
    }

    // MARK: Combined and Settings

    @Test func combinedShowsTheRingWithTwoReadings() async throws {
        final class Box { var headline: DropdownHeadline? }
        let box = Box()
        let summary = await SampleGPU().sampled().monitor.combinedSummary
            .onPreferenceChange(DropdownHeadlineKey.self) { headline in
                MainActor.assumeIsolated { box.headline = headline }
            }
        #expect(try await spoken(summary) == ["GPU load, 17%", "Renderer, 17%", "Tiler, 9%"])
        #expect(box.headline?.spokenText == "17%")
    }

    /// The ring has the value and the colour of its one line, so it needs no legend there.
    @Test func anOpenBlockHasTheGraph() async throws {
        let gpu = await SampleGPU().sampled()
        #expect(try await spoken(#require(gpu.monitor.combinedDetail)) == ["GPU history, Usage: 17%"])
        // The overview is always there in Combined, whatever is hidden in the GPU's own dropdown.
        gpu.customization?.setShown(false, sectionID: "overview")
        #expect(try await spoken(#require(gpu.monitor.combinedDetail)) == ["GPU history, Usage: 17%"])
        gpu.customization?.setShown(false, sectionID: "graph")
        #expect(gpu.monitor.combinedDetail == nil)
    }

    /// Its colours and apps, which the app shows for every module, are all there is to set.
    @Test func itHasNoOptionsOfItsOwn() {
        let monitor = SampleGPU().monitor
        #expect(monitor.settingsView == nil && monitor.settingsRows(in: .dropdownContents) == nil)
        #expect(SettingsTab.allCases.allSatisfy { monitor.settingsSections(in: $0) == nil })
        #expect(GPUDropdown.colorWells.map(\.id) == ["gpu", DropdownColorWell.sectionTitles.id])
        #expect(monitor.menuItems.map(\.id) == ["activityMonitor"])
    }

    /// gpu.png, to compare with Gpu.png, and the states the board doesn't have.
    @Test func rendersTheDropdown() async throws {
        func write(_ view: some View, _ name: String) throws {
            try ViewRenderer.write(
                view.environment(\.dropdownCommand, .openActivityMonitor)
                    .environment(\.openModuleSettings) {}
                    .environment(\.dropdownVisibleHeight, 2_000)
                    .background(Color(nsColor: .windowBackgroundColor)),
                named: name, width: 320)
        }
        let gpu = await SampleGPU().sampled(300)
        try write(gpu.monitor.detailView, "gpu")
        gpu.customization?.setShown(true, sectionID: "details")
        gpu.customization?.setShown(false, sectionID: "overview")
        try write(gpu.monitor.detailView, "gpu-details-without-overview")
        gpu.customization?.resetToStandard()
        try write(gpu.monitor.combinedSummary.padding(14), "gpu-combined")
        try write(
            VStack(spacing: 10) {
                gpu.monitor.combinedSummary
                gpu.monitor.combinedDetail
            }.padding(14),
            "gpu-combined-open")
        try write(SampleGPU().monitor.detailView, "gpu-loading")
        gpu.reader.statistics = nil
        await gpu.monitor.model.sample()
        try write(gpu.monitor.detailView, "gpu-no-data")
    }
}
