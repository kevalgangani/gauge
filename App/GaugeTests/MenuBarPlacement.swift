import AppKit

@testable import Gauge

extension StatusBarController {
    /// Waits until macOS has given every status item its place in the menu bar: the first ones after
    /// launch take half a second, longer on a busy Mac. A click on an item before that does nothing.
    func waitForItems() async {
        let deadline = ContinuousClock.now + .seconds(10)
        while !areItemsPlaced, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private var areItemsPlaced: Bool {
        let items = entries.values.map(\.statusItem) + [combined?.statusItem].compactMap(\.self)
        return items.allSatisfy { ($0.button?.window?.frame.height ?? 0) > 0 }
    }
}
