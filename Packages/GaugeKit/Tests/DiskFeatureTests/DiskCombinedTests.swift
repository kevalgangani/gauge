import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import DiskFeature

/// What Disk's block of the Combined dropdown adds once it is opened.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct DiskCombinedTests {
    @Test func anOpenBlockListsTheDisks() async throws {
        let fixture = DiskFixture()
        await fixture.read()
        let detail = try #require(fixture.monitor.combinedDetail)
        let spoken = try await fixture.spoken(detail)
        for name in ["Macintosh HD, ", "Backup, ", "Studio NAS, "] {
            #expect(spoken.contains { $0.hasPrefix(name) }, "\(name): \(spoken)")
        }
        #expect(!spoken.contains { $0.contains("Read") }, "\(spoken)")
    }

    @Test func aSectionWithoutADiskKeepsNoBlockOpen() async throws {
        let fixture = DiskFixture([boardStartup])
        await fixture.read()
        let present = fixture.customization.presentSections
        #expect(!present.contains("removable") && !present.contains("networkDisks"), "\(present)")
        #expect(present.contains("volumes"))
        fixture.customization.setShown(false, sectionID: "volumes")
        #expect(fixture.monitor.combinedDetail == nil)
    }
}
