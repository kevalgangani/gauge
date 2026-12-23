import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import CPUFeature

/// Pins the bars of the cores, and what "Group cores by type" does to them.
@Suite(.serialized) @MainActor struct CPUCoresSectionTests {
    private func view(_ cpu: SampleCPU) -> HostedView {
        HostedView(CPUCoresSection(model: cpu.monitor.model, preferences: cpu.preferences))
    }

    private func spoken(_ cpu: SampleCPU) async throws -> [String] {
        try await view(cpu).elements().map(\.spoken)
    }

    @Test func everyCoreIsReadWithItsKindAndLoad() async throws {
        let bars = try await spoken(await SampleCPU().sampled()).filter { $0.contains("core ") }
        #expect(bars.count == 14)
        #expect(
            bars.prefix(4) == [
                "Efficiency core 1, 62%", "Efficiency core 2, 48%", "Efficiency core 3, 34%", "Efficiency core 4, 24%",
            ])
        #expect(bars.dropFirst(4).first == "Performance core 1, 41%" && bars.last == "Performance core 10, 3%")
    }

    /// Equally wide, side by side, with a wider gap between the two kinds.
    @Test func theBarsStandInTwoBlocks() async throws {
        let view = view(await SampleCPU().sampled())
        let bars = try await view.elements().filter { $0.label.contains("core ") }.map(\.frame)
        try #require(bars.count == 14)
        // Frames are in whole points.
        #expect(bars.allSatisfy { abs($0.width - bars[0].width) <= 1 && $0.width > 8 })
        let gaps = zip(bars, bars.dropFirst()).map { $1.minX - $0.maxX }
        #expect(gaps[3] > gaps[2] + 4)
        #expect(gaps.enumerated().allSatisfy { $0.offset == 3 || abs($0.element - gaps[2]) <= 1 })
    }

    /// A bar is coloured from the bottom up to its load, on a track that is always there.
    @Test func aBarIsAsHighAsItsLoad() async throws {
        let cpu = await SampleCPU().sampled()
        let bars = CPUCoreBars(groups: CPUCoreGroup.groups(perCore: [1, 0.5, 0, 0], topology: SampleCPU.ungrouped))
        let image = try #require(ViewRenderer.image(of: bars, width: 292, isDark: false))
        let height = image.size.height
        /// The share of the bar's height that is drawn in full colour.
        func share(_ index: Int) -> Double {
            let x = 292 * (Double(index) + 0.5) / 4
            let rows = (0..<Int(height)).filter { (image.color(x: x, y: CGFloat($0) + 0.5)?.alphaComponent ?? 0) > 0.9 }
            return Double(rows.count) / height
        }
        #expect(share(0) > 0.95)
        #expect(abs(share(1) - 0.5) < 0.05)
        #expect(share(2) > 0 && share(2) < 0.12)
        #expect((image.color(x: 292 * 2.5 / 4, y: 4)?.alphaComponent ?? 0) > 0.02)
        withExtendedLifetime(cpu) {}
    }

    /// Off, as it is until turned on: the names and loads of the two kinds on one line.
    @Test func ungroupedTheKindsAreInTheLegend() async throws {
        let cpu = await SampleCPU().sampled()
        #expect(!cpu.preferences.groupsCoresByKind)
        #expect(try await spoken(cpu).suffix(2) == ["4 Efficiency, 42%", "10 Performance, 17%"])
    }

    @Test func groupedEachKindHasARow() async throws {
        let cpu = await SampleCPU().sampled()
        cpu.preferences.groupsCoresByKind = true
        #expect(try await spoken(cpu).suffix(2) == ["Efficiency, 4 cores, 42%", "Performance, 10 cores, 17%"])
    }

    /// Efficiency cores cyan, performance cores blue: the bars, and the dots before the names, which
    /// are also the key to the ring's colours.
    @Test(arguments: [false, true]) func eachKindHasItsColour(isGrouped: Bool) async throws {
        let cpu = await SampleCPU().sampled()
        cpu.preferences.groupsCoresByKind = isGrouped
        let section = CPUCoresSection(model: cpu.monitor.model, preferences: cpu.preferences)
        let image = try #require(ViewRenderer.image(of: section, width: 292, isDark: false))
        /// The kinds whose colours are drawn in full, in the order they come in along `points`.
        func kinds(_ points: [CGPoint]) -> [CoreKind] {
            points.reduce(into: []) { found, point in
                guard let color = image.color(x: point.x, y: point.y), color.alphaComponent > 0.95,
                    color.blueComponent > color.redComponent + 0.5
                else { return }
                let kind = color.greenComponent > 0.65 ? CoreKind.efficiency : .performance
                if found.last != kind { found.append(kind) }
            }
        }
        // The title is 14 high with 9 above and 7 below, then come the bars.
        let bottom = 30 + CPUCoreBars.height
        #expect(kinds((0..<292).map { CGPoint(x: Double($0) + 0.5, y: bottom - 1.5) }) == [.efficiency, .performance])
        // Down the first dots of the rows, or along the one line of the legend.
        let below = stride(from: bottom + 4, to: image.size.height, by: 0.5)
        let dots =
            isGrouped
            ? below.map { CGPoint(x: 4, y: $0) }
            : (0..<292).map { CGPoint(x: Double($0) + 0.5, y: bottom + 7 + 7) }
        #expect(kinds(dots) == [.efficiency, .performance])
    }

    /// As in 1.7.0: the bars keep their places, dimmed, and every core has no data.
    @Test func afterAFailedReadTheBarsStay() async throws {
        let cpu = await SampleCPU(results: []).sampled()
        let all = try await spoken(cpu)
        #expect(all.filter { $0.contains("core ") && $0.hasSuffix("No data") }.count == 14, "\(all)")
        cpu.preferences.groupsCoresByKind = true
        #expect(try await spoken(cpu).suffix(2) == ["Efficiency, 4 cores, No data", "Performance, 10 cores, No data"])
    }

    /// A virtual Mac doesn't say which cores are which.
    @Test func coresOfOneKindHaveNoNamesForIt() async throws {
        let start = ContinuousClock.now
        let results = (0..<2).map { index in
            let busy = UInt32(index * 25)
            return Result<CPUSnapshot, any Error>.success(
                CPUSnapshot(
                    cores: Array(
                        repeating: CPUTicks(user: busy, system: 0, idle: UInt32(index * 75), nice: 0), count: 4),
                    processes: [], timestamp: start + .seconds(index)))
        }
        let cpu = await SampleCPU(topology: SampleCPU.ungrouped, results: results).sampled()
        for isGrouped in [false, true] {
            cpu.preferences.groupsCoresByKind = isGrouped
            #expect(
                try await spoken(cpu) == ["Cores", "Core 1, 25%", "Core 2, 25%", "Core 3, 25%", "Core 4, 25%"])
        }
    }

    @Test func oneCoreIsCountedInTheSingular() async throws {
        let topology = CPUTopology(chipName: "Test", kinds: [(.efficiency, 1), (.performance, 13)])
        let cpu = await SampleCPU(topology: topology).sampled()
        cpu.preferences.groupsCoresByKind = true
        #expect(try await spoken(cpu).contains("Efficiency, 1 core, 62%"))
    }
}
