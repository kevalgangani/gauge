/// Polls `condition` on the main actor until it holds or `timeout` passes.
///
/// Use it instead of a fixed sleep before asserting on asynchronous work.
@MainActor public func waitUntil(
    timeout: Duration = .seconds(10), _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}
