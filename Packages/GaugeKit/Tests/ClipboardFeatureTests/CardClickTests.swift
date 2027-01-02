import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Clicks on the cards, as macOS sends them.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct CardClickTests {
    /// The finger often leaves the key before the button.
    @Test(arguments: ["bd", "bcd", "b"])
    func theKeysOfThePressDecideWhatAClickSelects(_ selected: String) async throws {
        let keys: NSEvent.ModifierFlags = ["bd": .command, "bcd": .shift][selected] ?? []
        try await WindowHarness.run { harness async throws in
            try await harness.open(with: "a", "b", "c", "d")
            try await harness.whileClickable { panel in
                let content = try #require(panel.contentView)
                let card = try #require(CardMenuView.find(try harness.harness.id("b"), in: content))
                try harness.harness.select("d")
                let before = harness.harness.selected
                // Another suite's window can have come to the front, and the first click only changes that. Two soon
                // after each other would be a double click.
                for _ in 0..<20 where harness.harness.selected == before {
                    panel.orderFrontRegardless()
                    try harness.click(CGPoint(x: 60, y: 100), of: card, in: panel, holding: keys)
                    try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval + 0.1))
                }
                #expect(harness.harness.selected.sorted().joined() == selected)
            }
        }
    }
}
