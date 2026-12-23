import Foundation

/// Starts work on the main thread outside of every task.
///
/// For AppKit calls that raise an Objective-C exception when something is wrong, or that run a loop
/// of their own, in which anything can raise one: a dialog, a window's animation, a close button.
/// An exception that leaves a task crashes the app a little later. AppKit catches it, but Swift is
/// left with the record of a task that is gone, and reads it at the next check of the actor.
public enum MainRunLoop {
    /// Runs `work` in the main run loop's next turn.
    public static func perform(_ work: @escaping @MainActor () -> Void) {
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated(work) }
    }
}
