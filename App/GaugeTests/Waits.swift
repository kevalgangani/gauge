import AppKit

@testable import Gauge

/// Waits until `condition` holds, letting the run loop turn. Returns false when it still doesn't after
/// ten seconds: far more than anything takes, so a busy Mac only makes a test slower.
@MainActor
func settles(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(10)
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return true
}

extension StatusBarController {
    /// Waits until macOS has placed the items in the menu bar. That takes a tenth of a second, or longer
    /// on a busy Mac, and until then a dropdown opened from an item never shows and macOS doesn't say so.
    func itemsArePlaced() async -> Bool {
        await settles {
            (entries.values.map(\.statusItem) + [combined?.statusItem].compactMap(\.self)).allSatisfy {
                guard let window = $0.button?.window else { return false }
                return window.screen != nil && window.frame.origin != .zero
            }
        }
    }
}
