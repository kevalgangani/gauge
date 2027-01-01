import SQLite3
import os

/// Stops long work in a database from any thread, and only that work.
///
/// SQLite's own way stops whatever runs on the connection, forgets a call that comes between two statements, and
/// must not be used once the connection is closed. This one knows when the work runs, and remembers the call.
package final class SQLiteInterrupter: Sendable {
    private struct State {
        /// Whether work that may be stopped runs or is still to come.
        var isAccepting = false
        var isStopped = false
        /// How often it was called.
        var calls = 0
        /// The connection, while the work runs on it.
        var handle: OpaquePointer?
    }

    // A connection's pointer isn't Sendable. It is used under the lock only, and taken out before it is closed.
    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    /// The moment some work was asked for.
    package struct Request: Sendable {
        fileprivate let calls: Int
    }

    /// To be taken when work is asked for that can't begin at once, and passed to ``accepting(since:_:)``.
    package func request() -> Request { Request(calls: state.withLock(\.calls)) }

    /// An interrupter that has nothing to stop yet.
    package init() {}

    /// Whether ``interrupt()`` was called for the current ``accepting(since:_:)``.
    package var isStopped: Bool { state.withLock(\.isStopped) }

    /// Runs `body`. Calls of ``interrupt()`` count from `request`, or else from now, until it returns; those at other
    /// times do nothing.
    package func accepting<T>(since request: Request? = nil, _ body: () throws -> T) rethrows -> T {
        state.withLock { state in
            let isStopped = request.map { $0.calls != state.calls } ?? false
            state = State(isAccepting: true, isStopped: isStopped, calls: state.calls)
        }
        defer { state.withLock { $0 = State(calls: $0.calls) } }
        return try body()
    }

    /// Stops what runs in ``SQLiteDatabase/interruptible(by:_:)``, or keeps it from starting. Returns at once.
    package func interrupt() {
        state.withLock { state in
            state.calls += 1
            guard state.isAccepting else { return }
            state.isStopped = true
            // Under the lock, so the work can't end and another statement begin, or the connection close, before this.
            if let handle = state.handle { sqlite3_interrupt(handle) }
        }
    }

    /// Begins work on `handle`. False when it was told to stop.
    fileprivate func begin(on handle: OpaquePointer?) -> Bool {
        state.withLockUnchecked { state in
            guard !state.isStopped else { return false }
            state.handle = handle
            return true
        }
    }

    /// The work is over, or its connection is about to close.
    fileprivate func end() { state.withLock { $0.handle = nil } }
}

extension SQLiteDatabase {
    /// How many of SQLite's steps are between two looks at whether it is to stop: well below a millisecond.
    private static let stepsBetweenLooks: Int32 = 1_000

    /// Runs `body`, whose statements `interrupter` can stop. They then fail with ``SQLiteError/interrupted``, and
    /// so does this if it was stopped before. What one of them had changed is undone, as with any that fails.
    package func interruptible<T>(by interrupter: SQLiteInterrupter, _ body: () throws -> T) throws -> T {
        guard interrupter.begin(on: handle) else { throw SQLiteError.interrupted }
        self.interrupter = interrupter
        // SQLite forgets a call that comes when no statement runs, so each one asks as well.
        sqlite3_progress_handler(
            handle, Self.stepsBetweenLooks,
            { context in
                guard let context else { return 0 }
                return Unmanaged<SQLiteInterrupter>.fromOpaque(context).takeUnretainedValue().isStopped ? 1 : 0
            }, Unmanaged.passUnretained(interrupter).toOpaque())
        defer {
            if handle != nil { sqlite3_progress_handler(handle, 0, nil, nil) }
            interrupter.end()
            self.interrupter = nil
        }
        return try body()
    }

    /// Takes the connection from who could stop it, before it closes.
    func endInterruptible() { interrupter?.end() }
}
