import Foundation
import Testing

/// Keeps the test run going whenever something stops the main run loop. A suite that presses
/// AppKit's controls needs it: `@Suite(.survivesRunLoopStops)`.
///
/// The test run waits in that loop and, stopped, ends at once, reporting success. Pressing a switch,
/// a segmented control or a menu makes AppKit wait for events, and its event thread ends such a
/// wait by queueing a stop of the loop. That can arrive after the wait and the test are over, so no
/// amount of waiting is enough. Instead, one more loop is run below the tests, which starts again
/// after every stop and is never left.
public struct SurvivesRunLoopStops: SuiteTrait, TestScoping {
    public func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        await MainLoopKeeper.installation.value
        try await function()
    }
}

extension Trait where Self == SurvivesRunLoopStops {
    /// See ``SurvivesRunLoopStops``.
    public static var survivesRunLoopStops: Self { Self() }
}

@MainActor private enum MainLoopKeeper {
    private(set) static var isInstalled = false

    /// Done once for the process. It is a timer's callout that stays in the new loop: from there
    /// the main queue, and so every test on the main actor, is still served.
    static let installation = Task { @MainActor in
        await withCheckedContinuation { (installed: CheckedContinuation<Void, Never>) in
            let timer = Timer(timeInterval: 0, repeats: false) { _ in
                MainActor.assumeIsolated { isInstalled = true }
                installed.resume()
                while true { CFRunLoopRunInMode(.defaultMode, .greatestFiniteMagnitude, false) }
            }
            RunLoop.main.add(timer, forMode: .default)
        }
    }
}

/// Runs `action`, such as the press of a control, inside a run loop of its own, and keeps that
/// loop running until `tookEffect` holds, or for ten seconds. The suite needs
/// ``SurvivesRunLoopStops``.
@MainActor public func inOwnRunLoop(
    _ action: @escaping @MainActor () -> Void, until tookEffect: () -> Bool = { true }
) {
    if !MainLoopKeeper.isInstalled {
        Issue.record("Add .survivesRunLoopStops to the suite, or a press here can end the whole test run.")
    }
    var isDone = false
    RunLoop.main.perform {
        MainActor.assumeIsolated {
            action()
            isDone = true
        }
    }
    let deadline = Date(timeIntervalSinceNow: 10)
    repeat {
        CFRunLoopRunInMode(.defaultMode, 0.05, false)
    } while !(isDone && tookEffect()) && Date() < deadline
}
