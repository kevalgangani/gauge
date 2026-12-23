/// The average of the readings of the last few seconds, for a figure that jumps about.
struct RecentAverage: Sendable {
    /// How long a reading counts for.
    let window: Duration
    private var readings: [(time: ContinuousClock.Instant, value: Double)] = []

    /// Creates one with no readings.
    init(window: Duration) {
        self.window = window
    }

    /// The average of the newest reading and those less than ``window`` older; `nil` without one.
    var value: Double? {
        readings.isEmpty ? nil : readings.reduce(0) { $0 + $1.value } / Double(readings.count)
    }

    /// Adds a reading taken at `time` and forgets the old ones. `nil`, no reading, forgets
    /// them all: an average must not outlive what it was made of.
    mutating func add(_ value: Double?, at time: ContinuousClock.Instant) {
        guard let value else {
            readings = []
            return
        }
        readings.removeAll { time - $0.time >= window }
        readings.append((time, value))
    }
}
