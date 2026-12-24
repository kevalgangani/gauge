import Foundation

/// Runs macOS's own command-line tools, for what no API tells.
enum SystemCommand {
    /// System Information's tool.
    static let systemProfiler = "/usr/sbin/system_profiler"

    /// Runs `executable` and returns what it prints. Gives up after `timeout`, or as soon as
    /// the calling task is cancelled (throwing `CancellationError`): the process is asked to
    /// stop, killed a second later if it hasn't, and not waited for.
    static func run(executable: String, arguments: [String], timeout: Duration) async throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        let result = ResumeOnce()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                result.set(continuation)
                guard !Task.isCancelled else {
                    result.resume(throwing: CancellationError())
                    return
                }
                launch(process, executable: executable, output: output, timeout: timeout, result: result)
            }
        } onCancel: {
            result.resume(throwing: CancellationError())
            stop(process)
        }
    }

    /// Starts `process` and resumes `result` with its output, or with an error when it fails
    /// or runs past `timeout`.
    private static func launch(
        _ process: Process, executable: String, output: Pipe, timeout: Duration, result: ResumeOnce
    ) {
        // Not `waitUntilExit()`: about once in 700 commands it misses the end and never returns, though the
        // process no longer counts as running.
        let end = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in end.signal() }
        do {
            try process.run()
        } catch {
            result.resume(throwing: SystemKitError.commandFailed(executable))
            return
        }
        // Cancelled while it was being launched: the cancellation handler found nothing to stop.
        if result.isResumed { stop(process) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout.timeInterval) {
            // Whatever became of the process. It changes nothing when the result is there.
            result.resume(throwing: SystemKitError.commandFailed(executable))
            stop(process)
        }
        // Read while it runs: output larger than the pipe's buffer would otherwise
        // block the process before it exits. The read ends when the process does.
        DispatchQueue.global().async {
            let data = output.fileHandleForReading.readDataToEndOfFile()
            end.wait()
            guard process.terminationStatus == 0 else {
                result.resume(throwing: SystemKitError.commandFailed(executable))
                return
            }
            result.resume(returning: data)
        }
    }

    /// Asks `process` to stop, if it is running, and kills it a second later if it hasn't.
    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }
}

/// Resumes a continuation once: the first of the timeout, a cancellation and the process's
/// end wins. An outcome that comes before the continuation is set is kept and delivered then.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data, any Error>?
    private var early: Result<Data, any Error>?
    private var resumed = false

    /// Whether an outcome has been delivered or kept.
    var isResumed: Bool { lock.withLock { resumed } }

    /// Takes the continuation, resuming it at once if an outcome came first.
    func set(_ continuation: CheckedContinuation<Data, any Error>) {
        let outcome: Result<Data, any Error>? = lock.withLock {
            guard let early else {
                self.continuation = continuation
                return nil
            }
            return early
        }
        if let outcome { continuation.resume(with: outcome) }
    }

    func resume(returning data: Data) {
        deliver(.success(data))
    }

    func resume(throwing error: any Error) {
        deliver(.failure(error))
    }

    private func deliver(_ outcome: Result<Data, any Error>) {
        let taken: CheckedContinuation<Data, any Error>? = lock.withLock {
            guard !resumed else { return nil }
            resumed = true
            guard let continuation else {
                early = outcome
                return nil
            }
            self.continuation = nil
            return continuation
        }
        taken?.resume(with: outcome)
    }
}

extension Duration {
    /// The duration in seconds, for Dispatch.
    fileprivate var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
