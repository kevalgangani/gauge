import GaugeCore
import Observation
import SystemKit
import os

/// Observable battery state shared by the menu bar label and the detail view.
///
/// Each `sample()` reads a new snapshot off the main actor. Unlike CPU there is no
/// baseline: the first successful read is shown right away.
@MainActor
@Observable
public final class BatteryModel {
    /// Consecutive failed reads after which data is reported as unavailable.
    static let failuresUntilUnavailable = 3
    /// How long macOS's maximum capacity is kept before it is read again: it changes by a
    /// percent over weeks, and reading it costs a child process.
    static let maximumCapacityInterval: Duration = .seconds(3600)

    /// How long the Mac's draw is averaged over. The SMC gives a new figure every second. Under
    /// a steady load of four busy cores it typically moved by 1.6 W from one second to the next,
    /// by over 3.7 W one time in ten, and between 24 and 34 W in all; at rest, around 9.5 W,
    /// single seconds reached 17 W. That is hard to read in a row that changes every second.
    /// Over 5 s the steps came down to 0.3 and 1.1 W. 3 s left them half as large again, and
    /// 10 s would take twice as long to follow a real change.
    static let systemWattsWindow: Duration = .seconds(5)

    /// The most recent successful snapshot.
    public private(set) var snapshot: BatterySnapshot?
    /// Recent charge fractions, oldest first.
    public private(set) var history: RingBuffer<Double>
    /// Health of the data: `.stale` before the first read and after a failed read,
    /// `.unavailable` after repeated failures or if the very first read fails.
    public private(set) var status: SampleStatus = .stale
    /// Counts successful samples, so history reports each one once.
    @ObservationIgnored public private(set) var sampleStamp = 0

    /// The snapshot views should display: `nil` when data is unavailable, so they show "—".
    var displayedSnapshot: BatterySnapshot? { status == .unavailable ? nil : snapshot }

    /// What the whole Mac draws, in watts, averaged over the last ``systemWattsWindow``. Views
    /// should display this: `nil` when it is unknown or data is unavailable.
    var displayedSystemWatts: Double? { status == .unavailable ? nil : recentSystemWatts.value }
    private var recentSystemWatts = RecentAverage(window: BatteryModel.systemWattsWindow)

    /// The maximum capacity macOS shows, once read; the last one is kept when a later read fails.
    private(set) var reportedMaximumCapacity: Double?
    /// The maximum capacity views should display: macOS's own figure, or the one worked out
    /// from the battery until that is read; `nil` when data is unavailable.
    var displayedMaximumCapacity: Double? {
        displayedSnapshot.flatMap { reportedMaximumCapacity ?? $0.maximumCapacity }
    }

    /// Keeps a sample from starting while another is still reading.
    @ObservationIgnored private var gate = SampleGate()
    @ObservationIgnored private let reader: any BatteryReading
    @ObservationIgnored private let now: () -> ContinuousClock.Instant
    /// When macOS's maximum capacity was last asked for.
    @ObservationIgnored private var maximumCapacityTime: ContinuousClock.Instant?
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private let logger = Log.logger(category: "battery")

    /// Creates a model reading from `reader`, keeping `historyCapacity` samples for the
    /// graph. Pass `now` only in tests.
    public init(
        reader: any BatteryReading, historyCapacity: Int = 300,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) {
        self.reader = reader
        self.now = now
        self.history = RingBuffer(capacity: historyCapacity)
    }

    /// Takes one sample and updates the published state.
    public func sample() async {
        guard gate.enter() else { return }
        repeat { await sampleOnce() } while gate.leave()
    }

    /// Asks macOS for its maximum capacity, at most every ``maximumCapacityInterval``.
    func refreshMaximumCapacity() async {
        let time = now()
        if let maximumCapacityTime, time - maximumCapacityTime < Self.maximumCapacityInterval { return }
        maximumCapacityTime = time
        if let reported = await reader.maximumCapacity() { reportedMaximumCapacity = reported }
    }

    private func sampleOnce() async {
        switch await Self.read(from: reader) {
        case .success(let snapshot):
            record(snapshot)
        case .failure(let error):
            recordFailure(error)
        }
    }

    /// Runs the (blocking) read on a background thread so the main actor stays responsive.
    private nonisolated static func read(from reader: any BatteryReading) async -> Result<BatterySnapshot, any Error> {
        await Task.detached(priority: .utility) {
            Result { try reader.read() }
        }.value
    }

    private func record(_ snapshot: BatterySnapshot) {
        self.snapshot = snapshot
        recentSystemWatts.add(snapshot.systemWatts, at: now())
        history.append(snapshot.charge)
        sampleStamp += 1
        consecutiveFailures = 0
        if status != .ok {
            logger.info("Battery readings available")
        }
        status = .ok
    }

    /// Keeps the last good values, so the UI shows them as stale rather than blanking.
    /// Logs only when the status changes, not on every failing tick.
    private func recordFailure(_ error: any Error) {
        consecutiveFailures += 1
        let neverSucceeded = snapshot == nil
        let newStatus: SampleStatus =
            neverSucceeded || consecutiveFailures >= Self.failuresUntilUnavailable ? .unavailable : .stale
        if newStatus != status {
            logger.error(
                """
                Battery read failed, now \(String(describing: newStatus), privacy: .public): \
                \(String(describing: error), privacy: .public)
                """
            )
        }
        status = newStatus
    }
}
