import AppKit
import GaugeTestSupport
import Testing

@testable import Gauge

extension StatusBarController {
    /// Waits until macOS has given every status item its place in the menu bar: the first ones after
    /// launch take half a second, longer on a busy Mac. A click on an item before that does nothing.
    func waitForItems(sourceLocation: SourceLocation = #_sourceLocation) async {
        if await !waitUntil({ self.areItemsPlaced }) {
            Issue.record("macOS hasn't placed the menu bar items in ten seconds", sourceLocation: sourceLocation)
        }
    }

    /// Whether every status item has its place.
    var areItemsPlaced: Bool {
        let items = entries.values.map(\.statusItem) + [combined?.statusItem].compactMap(\.self)
        return items.allSatisfy(Self.hasPlace)
    }
}
