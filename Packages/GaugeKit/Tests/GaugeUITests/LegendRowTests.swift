import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite @MainActor struct LegendRowTests {
    /// "—" would read "em dash".
    @Test func aMissingValueReadsNoData() async throws {
        let tree = HostedView(
            LegendRow(items: [
                LegendItem(color: .blue, label: "User", value: "—"),
                LegendItem(color: .red, label: "System", value: "12%"),
            ]))
        #expect(try await tree.elements().map(\.spoken) == ["User, No data", "System, 12%"])
    }
}
