import os

/// Turns failed reads into a ``SampleStatus``, by the rule every model follows, and logs when the status
/// changes, not on every failing tick.
///
/// The first failure without a value to fall back on is `.unavailable`. With one it is `.stale`, so the
/// last value stays, until the limit is reached in a row. It is drawn as before: that lasts seconds, and
/// dimming it would flicker. `.unavailable` stays until a read succeeds.
public struct FailureCounter: Sendable {
    /// Failed reads in a row after which data is unavailable, for a model that reads with the sampler.
    public static let usualLimit = 3

    private let limit: Int
    private let log: (logger: Logger, subject: String)?
    private var failures = 0
    private var status = SampleStatus.stale

    /// Creates a counter that logs nothing, for a model with a log of its own.
    public init(limit: Int = usualLimit) {
        self.limit = limit
        log = nil
    }

    /// Creates a counter that logs under `category` (see ``Log/logger(category:)``). `subject` says in short
    /// what is read, such as "CPU".
    public init(category: String, subject: String) {
        limit = Self.usualLimit
        log = (Log.logger(category: category), subject)
    }

    /// Records a successful read and returns `.ok`.
    public mutating func success() -> SampleStatus {
        failures = 0
        if status != .ok, let log { log.logger.info("\(log.subject, privacy: .public) readings available") }
        status = .ok
        return status
    }

    /// Records a failed read; `hasValue` says whether an earlier value is still there to show.
    public mutating func failure(_ error: any Error, hasValue: Bool) -> SampleStatus {
        failures += 1
        // Once it was unavailable only a good read brings a value back, whatever was reset meanwhile.
        let isGone = status == .unavailable || !hasValue || failures >= limit
        let new: SampleStatus = isGone ? .unavailable : .stale
        if new != status, let log {
            log.logger.error(
                """
                \(log.subject, privacy: .public) read failed, now \(String(describing: new), privacy: .public): \
                \(String(describing: error), privacy: .public)
                """
            )
        }
        status = new
        return status
    }

    /// Counts anew, as when sampling resumes after a pause. What is unavailable stays so.
    public mutating func reset() { failures = 0 }
}
