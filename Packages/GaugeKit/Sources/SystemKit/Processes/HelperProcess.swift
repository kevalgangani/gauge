import Foundation

/// A process that was started for one answer: what it prints, and how it ends. Each wait for it has an end, whatever
/// the process or those it started do.
///
/// `Process.waitUntilExit()` isn't used: on macOS 27 it can wait forever for a process that ended, when a thread other
/// than the one that started it waits.
public final class HelperProcess: @unchecked Sendable {
    /// How it ended.
    public struct Status: Equatable, Sendable {
        /// Whether it ended by itself or by a signal.
        public let reason: Process.TerminationReason
        /// What it ended with, or the signal.
        public let code: Int32

        /// An end with these.
        public init(reason: Process.TerminationReason, code: Int32) { (self.reason, self.code) = (reason, code) }
    }

    /// How long it has to end after it was asked to, before it is killed.
    private static let politeness: TimeInterval = 1
    /// How long to wait for what should come at once: its end after it was killed, and the end of what it printed after
    /// it ended. A process it started can keep that open.
    private static let patience: TimeInterval = 2
    /// How long it may go on after all it printed is there.
    private static let farewell: TimeInterval = 5

    private let process: Process
    private let output: FileHandle
    /// The most it may print.
    private let most: Int
    /// All that follows is used only here.
    private let queue = DispatchQueue(label: "io.github.keval6706.gauge.helper", qos: .userInitiated)
    private var source: (any DispatchSourceRead)?
    private var printed = Data()
    /// Whether nothing more is read.
    private var isRead = false
    private var status: Status?
    /// Whether nobody waits for its end any more: it came, or it is overdue.
    private var isOver = false
    private var isStopping = false
    private var readers: [CheckedContinuation<Data, Never>] = []
    private var waiters: [CheckedContinuation<Status?, Never>] = []

    /// Starts `process`, which wasn't started before, and gives it `input` to read. One that prints more than `most`
    /// bytes is stopped, and its answer is empty.
    public init(starting process: Process, input: Data? = nil, most: Int = .max) throws {
        self.process = process
        self.most = most
        let source = input.map { _ in Pipe() }
        if let source { process.standardInput = source }
        let pipe = Pipe()
        output = pipe.fileHandleForReading
        process.standardOutput = pipe
        // Before it starts, so that no end is missed. Until then this keeps the process and itself.
        process.terminationHandler = { [self] process in
            let status = Status(reason: process.terminationReason, code: process.terminationStatus)
            queue.async { self.end(with: status) }
        }
        do {
            try process.run()
        } catch {
            process.terminationHandler = nil
            throw error
        }
        queue.async { self.startReading() }
        if let input, let source { Self.write(input, to: source) }
    }

    /// Writes as fast as it is read. That ends with the process, whether it read all or not.
    private static func write(_ input: Data, to pipe: Pipe) {
        // Only the process reads. While this had the other end open too, nobody would notice that it is gone.
        try? pipe.fileHandleForReading.close()
        let handle = pipe.fileHandleForWriting
        // Otherwise writing to one that is gone ends this process.
        _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
        DispatchQueue.global(qos: .userInitiated).async {
            try? handle.write(contentsOf: input)
            try? handle.close()
        }
    }

    /// All it printed, once it ended or closed that.
    public func answer() async -> Data {
        await withCheckedContinuation { continuation in
            queue.async {
                guard self.isRead else { return self.readers.append(continuation) }
                continuation.resume(returning: self.printed)
            }
        }
    }

    /// How it ended; nil when it doesn't, although it was killed.
    public func end() async -> Status? {
        await withCheckedContinuation { continuation in
            queue.async {
                guard self.isOver else { return self.waiters.append(continuation) }
                continuation.resume(returning: self.status)
            }
        }
    }

    /// Ends it, by force if it takes too long. Returns at once.
    public func stop() { queue.async { self.stopNow() } }

    // MARK: On the queue

    private func stopNow() {
        guard !isOver, !isStopping else { return }
        isStopping = true
        process.terminate()
        queue.asyncAfter(deadline: .now() + Self.politeness) {
            guard !self.isOver else { return }
            kill(self.process.processIdentifier, SIGKILL)
            self.queue.asyncAfter(deadline: .now() + Self.patience) {
                self.end(with: nil)
                self.finishReading()
            }
        }
    }

    private func end(with status: Status?) {
        guard !isOver else { return }
        isOver = true
        self.status = status
        process.terminationHandler = nil
        for waiter in waiters { waiter.resume(returning: status) }
        waiters = []
        queue.asyncAfter(deadline: .now() + Self.patience) { self.finishReading() }
    }

    private func startReading() {
        let descriptor = output.fileDescriptor
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setEventHandler { self.readMore() }
        source.setCancelHandler { try? self.output.close() }
        self.source = source
        source.activate()
    }

    /// Takes what is there now.
    private func readMore() {
        guard !isRead else { return }
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(output.fileDescriptor, &buffer, buffer.count)
            if count > 0 {
                guard printed.count + count <= most else {
                    printed = Data()
                    stopReading()
                    return stopNow()
                }
                printed.append(contentsOf: buffer[..<count])
            } else if count < 0, errno == EINTR {
                continue
            } else if count < 0, errno == EAGAIN {
                return
            } else {
                return stopReading()
            }
        }
    }

    /// Takes what is there, and waits for no more.
    private func finishReading() {
        readMore()
        stopReading()
    }

    private func stopReading() {
        guard !isRead else { return }
        isRead = true
        source?.cancel()
        source = nil
        for reader in readers { reader.resume(returning: printed) }
        readers = []
        queue.asyncAfter(deadline: .now() + Self.farewell) { self.stopNow() }
    }
}
