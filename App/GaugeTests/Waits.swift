import Foundation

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
