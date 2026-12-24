import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import GaugeFeatures

/// Pins what every module puts into its block of the Combined dropdown.
@Suite(.serialized) @MainActor struct CombinedBlocksTests {
    /// The main graph and the busiest processes, for the modules that have them, Clock's cities and
    /// Disk's disks. The others have nothing to open, and their name leads straight to their dropdown.
    @Test func anOpenBlockShowsTheMainGraphAndTheProcesses() {
        let marked = FeatureRegistry.makeAll().reduce(into: [String: [String]]()) { result, feature in
            let ids = feature.dropdownCustomization?.sections.filter(\.isInCombined).map(\.id) ?? []
            if !ids.isEmpty { result[feature.featureID.rawValue] = ids }
        }
        #expect(
            marked == [
                "cpu": ["graph", "processes"], "gpu": ["graph"], "memory": ["pressure", "processes"],
                "sensors": ["graph"], "battery": ["graph", "energy"], "clock": ["worldClocks"],
                "network": ["traffic", "processes"], "disk": ["volumes", "networkDisks", "removable"],
            ])
    }

    /// The Combined dropdown draws the name of a module that doesn't, so nobody's is missing or there
    /// twice.
    @Test func everyModuleSaysRightlyWhetherItDrawsItsName() async throws {
        for feature in FeatureRegistry.makeAll() {
            let title = AnyView(Text(verbatim: "Its name"))
            let tree = HostedView(feature.combinedSummary.environment(\.overviewTitle, title))
            let names = try await tree.elements().filter { $0.spoken.contains("Its name") }
            #expect(names.count == (feature.hasNameInSummary ? 1 : 0), "\(feature.featureID)")
        }
    }
}
