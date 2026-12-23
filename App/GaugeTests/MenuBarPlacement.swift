import AppKit
import Testing

@testable import Gauge

extension StatusBarController {
    /// Waits until macOS has given every status item its place in the menu bar: the first ones after
    /// launch take half a second, longer on a busy Mac. A click on an item before that does nothing.
    func waitForItems(sourceLocation: SourceLocation = #_sourceLocation) async {
        let deadline = ContinuousClock.now + .seconds(10)
        while !areItemsPlaced, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        if !areItemsPlaced {
            Issue.record("macOS hasn't placed the menu bar items in ten seconds", sourceLocation: sourceLocation)
        }
    }

    /// Whether every status item has its place.
    var areItemsPlaced: Bool {
        let items = entries.values.map(\.statusItem) + [combined?.statusItem].compactMap(\.self)
        return items.allSatisfy(Self.hasPlace)
    }
}
