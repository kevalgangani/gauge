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
