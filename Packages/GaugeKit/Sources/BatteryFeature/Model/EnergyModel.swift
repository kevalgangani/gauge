import GaugeCore
import Observation
import SystemKit

/// The apps using the most processor energy now, sampled only while the dropdown is open.
///
/// A counter needs two readings, and the first opening has none. So ``open()`` takes one at
/// once and a second after ``firstInterval``, and the tile shows a spinner in between. From
/// then on ``sample()``, called on the sampler's ticks, averages since the reading before.
/// A reading from an earlier opening is never used: its average would cover the whole time
/// the dropdown was closed, not what is going on now.
@MainActor
@Observable
final class EnergyModel {
    /// Consecutive failed readings after which the list is unavailable.
    static let failuresUntilUnavailable = 3
    /// Shortest time worth averaging over. A tick right after the dropdown opened is closer
    /// than this to the first reading, and is dropped.
    static let minimumInterval: Duration = .milliseconds(500)

    /// The apps or processes using the most energy, highest first, in watts.
    private(set) var rows: [ProcessListRow<Double>] = []
    /// Whether ``rows`` was measured since the dropdown opened, so an empty list means
    /// "nothing to show" rather than "not here yet".
    private(set) var hasSample = false
    /// Whether the last readings worked.
    private(set) var status: SampleStatus = .stale

    /// How many rows to list; 0 hides the tile. A change applies to the last reading at once.
    var limit = 5 {
        didSet {
            if limit != oldValue { list() }
        }
    }
    /// Whether an app is one row, its helpers added in, or each process has its own. A change
    /// applies to the last reading at once.
    @ObservationIgnored var groupsProcesses = true {
        didSet {
            if groupsProcesses != oldValue { list() }
        }
    }

    /// Loading until something has been measured; unavailable only after failed readings.
    var loadState: LoadState { LoadState(status: status, hasData: hasSample) }
    /// Whether readings are being taken.
    var isOpen: Bool { opening != nil }

    /// Keeps a reading from starting while another is still running.
    @ObservationIgnored private var gate = SampleGate()
    @ObservationIgnored private let reader: any EnergyReading
    @ObservationIgnored private let firstInterval: Duration
    /// Whether it stops after one list, which is kept.
    @ObservationIgnored private var readsOnce = false
    /// Whether that one list is here.
    @ObservationIgnored private var holdsList = false
    /// Takes the first two readings; kept until ``close()``.
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// The reading the next one is compared with.
    @ObservationIgnored private var previous: EnergySnapshot?
    /// Every process's power as last measured, before grouping and cutting.
    @ObservationIgnored private var latest: (power: [ProcessSample<Double>], owners: ProcessOwners)?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private let failureLog = FailureTransitionLog(category: "battery", subject: "Process energy")

    /// Creates a model reading from `reader`. `firstInterval` is what the first list is averaged
    /// over, and so the wait for it: at least ``minimumInterval``, except in tests, whose
    /// readings carry times of their own.
    init(reader: any EnergyReading, firstInterval: Duration = .seconds(1)) {
        self.reader = reader
        self.firstInterval = firstInterval
    }

    /// The dropdown opened: takes the first two readings, then waits for ``sample()``. With `once`,
    /// nothing more is read once there is a list.
    func open(once: Bool = false) {
        readsOnce = once
        if !once { holdsList = false }
        guard opening == nil, !holdsList else { return }
        resetBaseline()
        // A list read again takes the place of the kept one, without a spinner between them.
        if !once || latest == nil { hasSample = false }
        failures = 0
        status = .stale
        opening = Task { [weak self, firstInterval] in
            await self?.sample()
            try? await Task.sleep(for: firstInterval)
            guard !Task.isCancelled else { return }
            await self?.sample()
        }
    }

    /// The dropdown closed: no more readings. The last list stays, for a dropdown that opens
    /// while monitoring is paused.
    func close() {
        opening?.cancel()
        opening = nil
        resetBaseline()
    }

    /// Lets the next ``open(once:)`` read a new list; with `keepingList` false the kept one is
    /// forgotten, so a spinner shows until the new one is here.
    func readAgain(keepingList: Bool = true) {
        holdsList = false
        if !keepingList { latest = nil }
    }

    /// Forgets the reading to compare with, so the next one is only a new baseline.
    func resetBaseline() {
        previous = nil
    }

    /// Takes one reading and lists what was used since the one before. Does nothing while closed.
    func sample() async {
        guard isOpen, gate.enter() else { return }
        repeat { await sampleOnce() } while gate.leave()
    }

    private func sampleOnce() async {
        guard isOpen else { return }
        let result = await Self.read(from: reader)
        guard isOpen else { return }
        switch result {
        case .success(let snapshot): record(snapshot)
        case .failure(let error): recordFailure(error)
        }
    }

    /// Runs the (blocking) reading on a background thread so the main actor stays responsive.
    private nonisolated static func read(from reader: any EnergyReading) async -> Result<EnergySnapshot, any Error> {
        await Task.detached(priority: .utility) {
            Result { try reader.read() }
        }.value
    }

    private func record(_ snapshot: EnergySnapshot) {
        failures = 0
        failureLog.recordSuccess()
        status = .ok
        guard let previous else {
            self.previous = snapshot
            return
        }
        let elapsed = snapshot.timestamp - previous.timestamp
        guard elapsed >= Self.minimumInterval else { return }
        latest = (
            processPower(from: previous.processes, to: snapshot.processes, elapsed: elapsed), snapshot.owners
        )
        self.previous = snapshot
        list()
        hasSample = true
        if readsOnce {
            holdsList = true
            close()
        }
    }

    /// Keeps the last list, so a single failure doesn't blank it.
    private func recordFailure(_ error: any Error) {
        failures += 1
        failureLog.recordFailure(error)
        let hasNothing = previous == nil && !hasSample
        status = hasNothing || failures >= Self.failuresUntilUnavailable ? .unavailable : .stale
    }

    private func list() {
        guard let latest else { return }
        rows = latest.owners.rows(
            for: latest.power, byApp: groupsProcesses, limit: limit, adding: +, rankedBy: { $0 })
    }
}
