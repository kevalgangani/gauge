import Foundation

/// Does something last when Gauge is told to stop by a signal, as `kill` and a logout in a hurry
/// do. Without it, a signal ends the process at once and no notification is sent.
///
/// It works off the main thread, so it also does while the main one is busy.
final class TerminationGuard: Sendable {
    /// What asks a process to stop: `kill`, Control-C in a terminal, and closing that terminal.
    static let requests = [SIGTERM, SIGINT, SIGHUP]
    /// The longest the last work may hold up the end. It takes a few milliseconds, and macOS
    /// gives apps several seconds at logout.
    static let patience: DispatchTimeInterval = .seconds(1)

    private let sources: [any DispatchSourceSignal]
    private let signals: [Int32]

    /// Starts listening for `signals`. On one, `lastWork` runs and then `end` with the signal,
    /// which by default lets it end the process as it would have.
    init(
        signals: [Int32] = requests, end: @escaping @Sendable (Int32) -> Void = TerminationGuard.obey,
        lastWork: @escaping @Sendable () -> Void
    ) {
        self.signals = signals
        let queue = DispatchQueue(label: "io.github.gauge.switcher.termination", qos: .userInteractive)
        sources = signals.map { number in
            let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
            source.setEventHandler {
                DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + Self.patience) { end(number) }
                lastWork()
                end(number)
            }
            source.resume()
            // A handler that does nothing keeps the process alive until then. Ignoring the signal
            // would too, but programs Gauge starts would ignore it as well.
            signal(number) { _ in }
            return source
        }
    }

    /// Afterwards the signals end the process again as they normally do.
    deinit {
        for number in signals { signal(number, SIG_DFL) }
        for source in sources { source.cancel() }
    }

    /// Ends the process by `number`, as if nobody had listened.
    static func obey(_ number: Int32) {
        signal(number, SIG_DFL)
        kill(getpid(), number)
    }
}
