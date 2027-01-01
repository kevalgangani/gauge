import AppKit
import GaugeCore
import OSLog

/// Holds quitting until a final flush is done, for at most `timeout`, and replies only once even
/// when quitting is asked for again while the flush is pending.
@MainActor
final class TerminationFlush {
    private static let logger = Log.logger(category: "history")

    private let timeout: Duration
    private var isPending = false

    init(timeout: Duration) {
        self.timeout = timeout
    }

    /// Starts `flush` and returns `.terminateLater`; calls `reply` once it finishes or times
    /// out. A request while one is pending returns `.terminateLater` and waits for that one.
    func begin(
        flush: @escaping @MainActor () async -> Void, reply: @escaping @MainActor () -> Void
    ) -> NSApplication.TerminateReply {
        guard !isPending else { return .terminateLater }
        isPending = true
        Task {
            if await !runWithTimeout(timeout, flush) {
                Self.logger.error("Saving didn't finish in time; quitting anyway")
            }
            reply()
        }
        return .terminateLater
    }
}

/// Runs `operation` and waits for it for at most `timeout`. Returns whether it finished in time.
///
/// A task group can't do this: it waits for every child before returning, and an operation that
/// awaits work outside it (such as `HistoryRecorder.flush()`, whose store call runs in its own
/// task) doesn't stop when cancelled. Here the operation keeps running after the timeout; only
/// the wait ends.
@MainActor
func runWithTimeout(_ timeout: Duration, _ operation: @escaping @MainActor () async -> Void) async -> Bool {
    await withCheckedContinuation { continuation in
        let resumer = ResumeOnce(continuation)
        let timer = Task {
            guard (try? await Task.sleep(for: timeout)) != nil else { return }
            resumer.resume(returning: false)
        }
        Task {
            await operation()
            timer.cancel()
            resumer.resume(returning: true)
        }
    }
}

/// Resumes a continuation the first time it is asked and ignores later calls.
@MainActor
private final class ResumeOnce {
    private var continuation: CheckedContinuation<Bool, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    func resume(returning value: Bool) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}
