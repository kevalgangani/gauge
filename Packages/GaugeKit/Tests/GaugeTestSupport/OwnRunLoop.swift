import AppKit
import Testing

/// Keeps the test run going whenever something stops the main run loop. A suite that presses
/// AppKit's controls needs it: `@Suite(.survivesRunLoopStops)`.
///
/// The test run waits in that loop and, stopped, ends at once, reporting success. Pressing a switch,
/// a segmented control or a menu makes AppKit wait for events, and its event thread ends such a
/// wait by queueing a stop of the loop. That can arrive after the wait and the test are over, so no
/// amount of waiting is enough. Instead, one more loop is run below the tests, which starts again
/// after every stop and is never left.
///
/// The app's own tests don't need it and it does nothing there: an app's loop goes on after a stop.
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

@MainActor enum MainLoopKeeper {
    /// Whether a stop of the main run loop is harmless.
    fileprivate static var isLoopKept: Bool { isInstalled || NSApplication.shared.isRunning }
    private static var isInstalled = false
    /// How many runs of the main loop are on top of the one that the test run waits in.
    private(set) static var innerLoops = 0

    /// Done once for the process. It is a timer's callout that stays in the new loop: from there
    /// the main queue, and so every test on the main actor, is still served.
    ///
    /// Never inside a loop that a test runs for a while, in a suite without the trait: that one could
    /// not end any more, and its test would wait for ever. The timer comes again until it is over.
    static let installation = Task { @MainActor in
        guard !NSApplication.shared.isRunning else { return }
        // This is the outermost loop: one that a test runs doesn't serve the main queue.
        countInnerLoops()
        await withCheckedContinuation { (installed: CheckedContinuation<Void, Never>) in
            let timer = Timer(timeInterval: 0.01, repeats: true) { timer in
                guard MainActor.assumeIsolated({ innerLoops == 0 }) else { return }
                timer.invalidate()
                MainActor.assumeIsolated { isInstalled = true }
                installed.resume()
                while true { CFRunLoopRunInMode(.defaultMode, .greatestFiniteMagnitude, false) }
            }
            RunLoop.main.add(timer, forMode: .default)
        }
    }

    private static func countInnerLoops() {
        let ends: CFRunLoopActivity = [.entry, .exit]
        let observer = CFRunLoopObserverCreateWithHandler(nil, ends.rawValue, true, 0) { _, end in
            MainActor.assumeIsolated { innerLoops += end == .entry ? 1 : -1 }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}

/// Runs `action`, such as the press of a control, inside a run loop of its own, and keeps that
/// loop running until `tookEffect` holds, or for ten seconds. The suite needs
/// ``SurvivesRunLoopStops``, except in the app's own tests.
@MainActor public func inOwnRunLoop(
    _ action: @escaping @MainActor () -> Void, until tookEffect: () -> Bool = { true }
) {
    if !MainLoopKeeper.isLoopKept {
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
