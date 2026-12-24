import Foundation
import os

/// Runs macOS's own command-line tools, for what no API tells.
enum SystemCommand {
    /// System Information's tool.
    static let systemProfiler = "/usr/sbin/system_profiler"

    /// Runs `executable` and returns what it prints. Gives up after `timeout`, or as soon as
    /// the calling task is cancelled (throwing `CancellationError`): the process is asked to
    /// stop, killed a second later if it hasn't, and not waited for.
    static func run(executable: String, arguments: [String], timeout: Duration) async throws -> Data {
        let command = RunningCommand(executable: executable, arguments: arguments)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { command.start(timeout: timeout, answering: $0) }
        } onCancel: {
            command.finish(.failure(CancellationError()))
        }
    }
}

/// One run of a command, which answers exactly once: with the output, or with an error when it can't be
/// started, fails, takes too long or is cancelled.
///
/// Nothing here waits on a thread. Foundation's `waitUntilExit()` misses the end of about one command in
/// 700 and then never returns, and a program the command left behind can hold its output open for as long
/// as it likes. So the end and the output report themselves, and the time limit answers whatever became
/// of either.
private final class RunningCommand: @unchecked Sendable {
    private struct State {
        /// Whoever waits for the answer; nil before the start and once they have it.
        var continuation: CheckedContinuation<Data, any Error>?
        var isLaunched = false
        var output = Data()
        var hasOutputEnded = false
        /// What the process ended with; nil until it has.
        var status: Int32?
        /// The answer, which can come before anybody waits: a task may be cancelled from the start.
        var outcome: Result<Data, any Error>?
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let process = Process()
    private let output: DispatchIO
    private let failure: SystemKitError

    init(executable: String, arguments: [String]) {
        failure = .commandFailed(executable)
        let pipe = Pipe()
        // The pipe closes with its last user.
        output = DispatchIO(
            type: .stream, fileDescriptor: pipe.fileHandleForReading.fileDescriptor, queue: .global()
        ) { _ in withExtendedLifetime(pipe) {} }
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
    }

    /// Starts the process, unless it was cancelled already, and answers `continuation`.
    func start(timeout: Duration, answering continuation: CheckedContinuation<Data, any Error>) {
        let early = state.withLockUnchecked { state in
            if state.outcome == nil { state.continuation = continuation }
            return state.outcome
        }
        if let early { return continuation.resume(with: early) }
        // Set before the start: the process can end at once.
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            self?.note { $0.status = status }
        }
        do { try process.run() } catch { return finish(.failure(failure)) }
        let isOver = state.withLockUnchecked { state in
            state.isLaunched = true
            return state.outcome != nil
        }
        // Cancelled while it was being started, when there was nothing to stop yet.
        if isOver { return stop() }
        // Read while it runs: a process whose output fills the pipe waits until somebody does.
        output.read(offset: 0, length: .max, queue: .global()) { [weak self] isDone, data, error in
            guard let self else { return }
            // What came until then may not be all.
            guard error == 0 else { return finish(.failure(failure)) }
            note {
                if let data { $0.output.append(contentsOf: data) }
                $0.hasOutputEnded = isDone
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout.timeInterval) { [weak self] in
            guard let self else { return }
            finish(.failure(failure))
        }
    }

    /// Takes down what became of the process or its output, and answers once both have ended.
    private func note(_ change: (inout State) -> Void) {
        let ended: (status: Int32, output: Data)? = state.withLockUnchecked { state in
            change(&state)
            guard state.hasOutputEnded, let status = state.status else { return nil }
            return (status, state.output)
        }
        if let ended { finish(ended.status == 0 ? .success(ended.output) : .failure(failure)) }
    }

    /// Answers with `outcome` and stops the process if it still runs. Only the first answer counts.
    func finish(_ outcome: Result<Data, any Error>) {
        let (isFirst, isLaunched, continuation) = state.withLockUnchecked { state in
            guard state.outcome == nil else { return (false, false, CheckedContinuation<Data, any Error>?.none) }
            state.outcome = outcome
            defer { state.continuation = nil }
            return (true, state.isLaunched, state.continuation)
        }
        guard isFirst else { return }
        continuation?.resume(with: outcome)
        if isLaunched { stop() }
    }

    /// Reads no more, asks the process to stop if it is running, and kills it a second later if it hasn't.
    private func stop() {
        output.close(flags: .stop)
        guard process.isRunning else { return }
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [process] in
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }
}

extension Duration {
    /// The duration in seconds, for Dispatch.
    fileprivate var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
