import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import BatteryFeature
@testable import CPUFeature
@testable import DiskFeature
@testable import GPUFeature
@testable import MemoryFeature
@testable import NetworkFeature
@testable import SensorsFeature

/// Pins what the graphs of all modules say before there is anything to draw, in the words of the ring
/// beside them.
@Suite(.serialized) @MainActor struct GraphStateTests {
    private static let graphs: [(module: FeatureID, names: [String])] = [
        ("cpu", ["CPU history", "Load average history"]), ("gpu", ["GPU history"]), ("memory", ["Memory history"]),
        ("sensors", ["Temperature history", "Fan history"]), ("network", ["Network history"]),
        ("disk", ["Disk Activity"]), ("battery", ["Battery charge history"]),
    ]

    /// What VoiceOver hears at each graph, by its name.
    private func words(of modules: MadeUpModules) async throws -> [String: String] {
        var found: [String: String] = [:]
        for (module, names) in Self.graphs {
            let customization = modules[module].dropdownCustomization
            for section in customization?.sections ?? [] { customization?.setShown(true, sectionID: section.id) }
            let spoken = try await HostedView(modules[module].detailView).elements().map(\.spoken)
            for name in names {
                let graph = try #require(spoken.first { $0.hasPrefix(name + ", ") }, "\(name): \(spoken)")
                found[name] = String(graph.dropFirst(name.count + 2))
            }
        }
        return found
    }

    @Test(arguments: [(MadeUpModules.Mac.starting, "Loading"), (.unreadable, "No data")])
    func aGraphWithoutAReadingSaysWhy(mac: MadeUpModules.Mac, words: String) async throws {
        let found = try await self.words(of: await MadeUpModules(mac))
        #expect(found.count == 9 && found.values.allSatisfy { $0 == words }, "\(found)")
    }

    /// Three graphs draw what changed from one reading to the next.
    @Test func afterOneReadingNoGraphSaysThereIsNoData() async throws {
        let modules = await MadeUpModules(.starting)
        await (modules["cpu"] as? CPUMonitor)?.model.sample()
        await (modules["gpu"] as? GPUMonitor)?.model.sample()
        await (modules["memory"] as? MemoryMonitor)?.model.sample()
        await (modules["sensors"] as? SensorsMonitor)?.model.sample()
        await (modules["network"] as? NetworkMonitor)?.model.sample()
        await (modules["disk"] as? DiskMonitor)?.model.sample()
        await (modules["battery"] as? BatteryMonitor)?.model.sample()
        let found = try await words(of: modules)
        let loading = found.filter { $0.value == "Loading" }.keys.sorted()
        #expect(loading == ["CPU history", "Disk Activity", "Network history"], "\(found)")
        #expect(!found.values.contains("No data"), "\(found)")
    }

    /// The histories stay. A module that measures again after its next reading has a value, as Sensors and
    /// Battery, shows the last one until then.
    @Test func afterAStopNoOldValueIsReadAsNow() async throws {
        let modules = await MadeUpModules(.fine)
        for module in modules.all { module.stop() }
        // What Disk does as it is started again, before its first reading.
        (modules["disk"] as? DiskMonitor)?.model.reset()
        let found = try await words(of: modules)
        let loading = [
            "CPU history", "Disk Activity", "GPU history", "Load average history", "Memory history",
            "Network history",
        ]
        #expect(found.filter { $0.value == "Loading" }.keys.sorted() == loading, "\(found)")
        #expect(found.count == 9 && !found.values.contains("No data"), "\(found)")
    }
}
