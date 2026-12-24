import AppKit

/// Polls `condition` on the main actor until it holds or `timeout` passes.
///
/// Use it instead of a fixed sleep before asserting on asynchronous work. The time is only for a test that
/// fails: on a busy Mac anything can take seconds.
///
/// - Parameters:
///   - timeout: How long to wait at most.
///   - step: Runs before each look, for a view that is laid out only when asked.
///   - condition: What is waited for.
/// - Returns: Whether it came to hold.
@MainActor public func waitUntil(
    timeout: Duration = .seconds(10), each step: @MainActor () -> Void = {}, _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    step()
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
        step()
    }
    return true
}

extension NSWindow {
    /// Lays out its content now rather than with the next frame, for ``waitUntil(timeout:each:_:)``.
    public func layOut() { contentView?.layoutSubtreeIfNeeded() }
}
