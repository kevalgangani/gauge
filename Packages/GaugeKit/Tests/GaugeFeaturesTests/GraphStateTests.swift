import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

/// Pins what the graphs of all modules say before there is anything to draw, in the words of the ring
/// beside them.
@Suite(.serialized) @MainActor struct GraphStateTests {
    private static let graphs: [(module: FeatureID, names: [String])] = [
        ("cpu", ["CPU history", "Load average history"]), ("gpu", ["GPU history"]), ("memory", ["Memory history"]),
        ("sensors", ["Temperature history", "Fan history"]), ("network", ["Network history"]),
        ("disk", ["Disk Activity"]), ("battery", ["Battery charge history"]),
    ]

    @Test(arguments: [(MadeUpModules.Mac.starting, "Loading"), (.unreadable, "No data")])
    func aGraphWithoutAReadingSaysWhy(mac: MadeUpModules.Mac, words: String) async throws {
        let modules = await MadeUpModules(mac)
        for (module, names) in Self.graphs {
            let customization = modules[module].dropdownCustomization
            for section in customization?.sections ?? [] { customization?.setShown(true, sectionID: section.id) }
            let spoken = try await HostedView(modules[module].detailView).elements().map(\.spoken)
            for name in names { #expect(spoken.contains("\(name), \(words)"), "\(spoken)") }
        }
    }
}
