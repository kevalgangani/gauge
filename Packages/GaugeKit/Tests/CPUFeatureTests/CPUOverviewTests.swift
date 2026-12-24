import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import CPUFeature

/// Pins the ring, the readings beside it, and what stands under it for a hidden section.
@Suite(.serialized) @MainActor struct CPUOverviewTests {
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

    /// What a hidden section would have said about the ring stands under it: the kinds of cores, which
    /// are the key to its colours, and the shares of the load. Not in Combined, which has no room.
    @Test(arguments: [["graph"], ["cores"], ["cores", "graph"]])
    func aHiddenSectionLeavesItsLegendUnderTheRing(hidden: [String]) async throws {
        let cpu = await SampleCPU(saved: [
            "dropdown.cpu.sections": ["graph", "gpu", "loadAverage", "cores", "processes", "apps"],
            "dropdown.cpu.hidden": hidden,
        ]).sampled()
        let kinds = hidden.contains("cores") ? ["4 Efficiency, 42%", "10 Performance, 17%"] : []
        let shares = hidden.contains("graph") ? ["System, 8%", "User, 16%", "Idle, 76%"] : []
        let all = try await spoken(cpu.dropdown())
        let next = hidden.contains("graph") ? SampleCPU.gpuLine : "Usage history"
        #expect(try part(all, from: "Apple M4 Max, 14 cores", to: next) == ["Apple M4 Max, 14 cores"] + kinds + shares)
        // Each stands there once, with its section or in its place.
        for text in ["4 Efficiency, 42%", "10 Performance, 17%", "System, 8%", "User, 16%"] {
            #expect(all.filter { $0 == text }.count == 1, "\(text)")
        }
        #expect(try await spoken(cpu.monitor.combinedSummary).count == 3)
    }

    /// One kind of core needs no key.
    @Test func withOneKindOfCoreNothingIsUnderTheRing() async throws {
        let cpu = await SampleCPU(topology: SampleCPU.ungrouped).sampled()
        cpu.customization?.setShown(false, sectionID: "cores")
        #expect(
            try part(await spoken(cpu.dropdown()), from: "Apple Silicon, 4 cores", to: "Usage history") == [
                "Apple Silicon, 4 cores"
            ])
    }

    /// The colours of the ring are the cores'. A dot before "User" would name one of its segments.
    @Test func onlyTheKindsOfCoresHaveDotsUnderTheRing() async throws {
        let cpu = await SampleCPU().sampled()
        func hasColour(_ matches: (NSColor) -> Bool, kinds: Bool, shares: Bool) throws -> Bool {
            let overview = CPUOverview(model: cpu.monitor.model, showsCoreKinds: kinds, showsShares: shares)
            let image = try #require(ViewRenderer.image(of: overview, width: 292, isDark: false))
            // The ring ends 15 above the bottom, or that much above the legends.
            let plain = try #require(
                ViewRenderer.image(of: CPUOverview(model: cpu.monitor.model), width: 292, isDark: false))
            return stride(from: plain.size.height - 14, to: image.size.height, by: 1).contains { row in
                (0..<292).contains { column in
                    let color = image.color(x: CGFloat(column) + 0.5, y: row + 0.5)
                    return color.map { $0.alphaComponent > 0.9 && matches($0) } ?? false
                }
            }
        }
        func isBlue(_ color: NSColor) -> Bool { color.blueComponent > color.redComponent + 0.5 }
        func isRed(_ color: NSColor) -> Bool { color.redComponent > color.blueComponent + 0.5 }
        #expect(try hasColour(isBlue, kinds: true, shares: false))
        #expect(try !hasColour(isBlue, kinds: false, shares: true))
        #expect(try !hasColour(isRed, kinds: true, shares: true))
    }
}
