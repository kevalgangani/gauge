import Foundation

/// Runs `action`, such as the press of a control, inside a run loop of its own.
///
/// AppKit's switches, segmented controls and menus stop the run loop they are used in, which would
/// otherwise be the one the whole test run waits in: it then ends at once, reporting success. The
/// stop comes some time after the press, so the loop is left only once `tookEffect` holds and
/// nothing has stopped it for a while, or after ten seconds. A press can also cause no stop at all.
@MainActor public func inOwnRunLoop(
    _ action: @escaping @MainActor () -> Void, until tookEffect: () -> Bool = { true }
) {
    RunLoop.main.perform { MainActor.assumeIsolated(action) }
    let deadline = Date(timeIntervalSinceNow: 10)
    var quietSince = Date()
    while Date() < deadline, Date().timeIntervalSince(quietSince) < 0.5 {
        if CFRunLoopRunInMode(.defaultMode, 0.05, false) == .stopped || !tookEffect() { quietSince = Date() }
    }
}
