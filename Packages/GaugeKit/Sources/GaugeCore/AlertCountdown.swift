import Foundation

/// A moment on two clocks: one that stops while the Mac sleeps and one that doesn't.
public struct AlertTime: Sendable, Equatable {
    /// The clock that stops while the Mac sleeps.
    public var awake: SuspendingClock.Instant
    /// The clock that runs on while the Mac sleeps.
    public var total: ContinuousClock.Instant

    /// Creates a moment; tests move both clocks by hand.
    public init(awake: SuspendingClock.Instant, total: ContinuousClock.Instant) {
        self.awake = awake
        self.total = total
    }

    /// This moment.
    public static var now: AlertTime { AlertTime(awake: .now, total: .now) }

    /// Whether the Mac slept between `earlier` and this moment, for a second or more.
    public func sleptSince(_ earlier: AlertTime) -> Bool {
        (total - earlier.total) - (awake - earlier.awake) >= .seconds(1)
    }
}

/// What has to outlast Gauge about an item's last alert, or a login would send it again.
public struct AlertRecord: Sendable, Equatable {
    /// When it was sent, by the wall clock; the other clocks start over with the Mac.
    public let lastSent: Date
    /// Whether the value is known to have returned to normal since.
    public let hasReturned: Bool

    /// Creates a record.
    public init(lastSent: Date, hasReturned: Bool) {
        self.lastSent = lastSent
        self.hasReturned = hasReturned
    }
}

/// Decides when one item's alert is due, from whether its value is past the limit at each
/// sampler tick.
///
/// It is due once the value has stayed past the limit for ``holdTime``, not counting sleep.
/// After it was sent, it is due again only once the value has returned to normal and stayed
/// past the limit again, and ``repeatInterval`` has passed.
public struct AlertCountdown: Sendable, Equatable {
    /// How long the value must stay past the limit. The notification's text and Settings
    /// say it too.
    public static let holdTime: Duration = .seconds(30)
    /// The least time between two alerts of one item, asleep or awake.
    public static let repeatInterval: Duration = .seconds(30 * 60)

    /// Since when the value is known to be past the limit without a break.
    private var pastSince: SuspendingClock.Instant?
    /// The limit ``pastSince`` was measured against.
    private var limit: Double?
    /// Whether the value returned to normal since the last alert.
    private var hasReturned = true
    private var lastSent: ContinuousClock.Instant?
    /// ``lastSent`` before the last alert, in case that one can't be shown.
    private var sentBefore: ContinuousClock.Instant?

    /// Creates a countdown that hasn't started.
    public init() {}

    /// Creates one that goes on from `record`, where `date` is the wall clock at `now`. What the
    /// value did while Gauge wasn't running is unknown, which is no return to normal.
    public init(restoring record: AlertRecord, at now: AlertTime, date: Date) {
        // Never in the future, should the clock have been set back since.
        lastSent = now.total - .seconds(max(date.timeIntervalSince(record.lastSent), 0))
        hasReturned = record.hasReturned
    }

    /// What to keep for the next launch, where `date` is the wall clock at `now`; nil once the
    /// last alert no longer holds up the next one.
    public func record(at now: AlertTime, date: Date) -> AlertRecord? {
        guard let lastSent else { return nil }
        let elapsed = now.total - lastSent
        guard !hasReturned || elapsed < Self.repeatInterval else { return nil }
        return AlertRecord(lastSent: date.addingTimeInterval(-(elapsed / .seconds(1))), hasReturned: hasReturned)
    }

    /// Takes whether the value is past `limit` at `now` and returns whether an alert is due.
    /// It stays due until ``sent(at:)`` or until the value returns.
    public mutating func update(isPast: Bool, limit: Double, at now: AlertTime) -> Bool {
        guard isPast else {
            reset()
            return false
        }
        if self.limit != limit { pastSince = nil }
        self.limit = limit
        guard let pastSince else {
            self.pastSince = now.awake
            return false
        }
        guard hasReturned, now.awake - pastSince >= Self.holdTime else { return false }
        return lastSent.map { now.total - $0 >= Self.repeatInterval } ?? true
    }

    /// The value is unknown for now: a missing reading, or time the Mac slept or monitoring was
    /// paused. The time past the limit starts over, and nothing says the value returned.
    public mutating func interrupt() {
        pastSince = nil
    }

    /// Starts over, as when the value returned to normal or the alert was turned off. The last
    /// alert still counts for ``repeatInterval``.
    public mutating func reset() {
        pastSince = nil
        hasReturned = true
    }

    /// The due alert is on its way.
    public mutating func sent(at now: AlertTime) {
        sentBefore = lastSent
        lastSent = now.total
        hasReturned = false
    }

    /// The alert just sent couldn't be shown, so it doesn't count. It is due again if the value
    /// stays past the limit for another ``holdTime``.
    public mutating func sendFailed() {
        lastSent = sentBefore
        reset()
    }
}
