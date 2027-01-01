import Foundation
import os

/// What ends a process that was started only to answer something, when nobody else would.
public enum HelperLife {
    /// Ends this process with the one that started it, such as after a crash of that. To be called first.
    public static func endWithParent() {
        // Without one, launchd is the parent, which is number 1.
        let parent = getppid()
        guard parent != 1 else { exit(1) }
        whenGone(parent) { _exit(1) }
    }

    /// Runs `action` once `process` has ended, also if it had before. It may run twice.
    static func whenGone(_ process: pid_t, _ action: @escaping @Sendable () -> Void) {
        let source = DispatchSource.makeProcessSource(
            identifier: process, eventMask: .exit, queue: .global(qos: .userInitiated))
        // It keeps itself until then.
        source.setEventHandler {
            source.cancel()
            action()
        }
        source.activate()
        if kill(process, 0) != 0, errno == ESRCH { action() }
    }
}

/// Looks every few milliseconds how much memory this process takes, on a thread of its own: what takes too much, such
/// as the decoding of a picture, can't be interrupted.
public final class MemoryWatch: Sendable {
    private static let pause: TimeInterval = 0.002
    private let isStopped = OSAllocatedUnfairLock(initialState: false)

    /// Watches from before this returns. With more than `limit` bytes, as Activity Monitor counts them, `onExcess` runs
    /// once on that thread, and the watch is over.
    public convenience init(limit: UInt64, onExcess: @escaping @Sendable () -> Void) {
        self.init(limit: limit, read: { Processes.memoryFootprint(of: getpid()) ?? 0 }, onExcess: onExcess)
    }

    init(limit: UInt64, read: @escaping @Sendable () -> UInt64, onExcess: @escaping @Sendable () -> Void) {
        let hasBegun = DispatchSemaphore(value: 0)
        let thread = Thread { [isStopped] in
            let isTooMuch = read() > limit
            hasBegun.signal()
            if isTooMuch { return onExcess() }
            while !isStopped.withLock({ $0 }) {
                if read() > limit { return onExcess() }
                Thread.sleep(forTimeInterval: Self.pause)
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        hasBegun.wait()
    }

    /// Ends the watch. Without this it goes on as long as the process.
    public func stop() { isStopped.withLock { $0 = true } }
}
