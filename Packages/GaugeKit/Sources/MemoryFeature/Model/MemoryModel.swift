import GaugeCore
import Observation
import SystemKit
import os

/// Observable memory state shared by the menu bar label and the detail view.
///
/// Memory figures are instantaneous, so unlike CPU there is no baseline: the first
/// successful sample is shown right away.
@MainActor
@Observable
public final class MemoryModel {
    /// Consecutive failed reads after which data is reported as unavailable.
    static let failuresUntilUnavailable = 3

    /// The latest memory use; `nil` until the first successful sample.
    public private(set) var usage: MemoryUsage?
    /// The latest swap usage; `nil` when unknown.
    public private(set) var swap: SwapUsage?
    /// The latest pressure level; `nil` when unknown.
    public private(set) var pressure: MemoryPressure?
    /// Pages read in and written out per second over the last interval; `nil` until two
    /// samples have arrived.
    public private(set) var pageRates: PageRates?
    /// Recent used fractions, oldest first, for the menu bar graph.
    public private(set) var history: RingBuffer<Double>
    /// Recent usage, oldest first, for the dropdown's stacked graph.
    public private(set) var usageHistory: RingBuffer<MemoryUsage>
    /// Counts stored readings, so history can report each one once.
    @ObservationIgnored public private(set) var sampleStamp = 0
    /// The largest apps or processes by footprint, in bytes; empty unless `includeProcesses` is on.
    public private(set) var topProcesses: [ProcessListRow<UInt64>] = []
    /// Health of the data: `.stale` before the first read and after a failed read,
    /// `.unavailable` after repeated failures or if the very first read fails.
    public private(set) var status: SampleStatus = .stale
    /// Whether to also sample per-process footprints (more expensive; on while the detail view is open).
    public var includeProcesses = false {
        didSet {
            if includeProcesses && !oldValue {
                hasProcessSample = false
                holdsProcesses = false
            }
        }
    }
    /// Whether the processes are read until there is one list, which is then kept: for the picture
    /// of the dropdown in Settings.
    @ObservationIgnored var readsProcessesOnce = false
    /// Whether that one list is here.
    @ObservationIgnored private(set) var holdsProcesses = false
    /// Whether the next sample reads the processes.
    var samplesProcesses: Bool { includeProcesses && !(readsProcessesOnce && holdsProcesses) }
    /// `true` once a sample taken with `includeProcesses` on has arrived, so an empty
    /// `topProcesses` then means "nothing to show" rather than "not here yet".
    /// Cleared when process sampling is switched on and by `reset()`.
    public private(set) var hasProcessSample = false
    /// How many of the largest rows each sample keeps in `topProcesses`.
    @ObservationIgnored var processLimit = 5
    /// Whether `topProcesses` has one row per app, its helpers added in, or one per process.
    @ObservationIgnored var groupsProcesses = true
    /// Whether inactive app memory counts as free in `usage`.
    @ObservationIgnored var countsInactiveAsFree = false

    /// The usage views should display: `nil` when data is unavailable, so they show "—".
    var displayedUsage: MemoryUsage? { status == .unavailable ? nil : usage }
    /// The swap usage views should display: `nil` when data is unavailable, so it shows "—".
    var displayedSwap: SwapUsage? { status == .unavailable ? nil : swap }
    /// The pressure level views should display: `nil` when data is unavailable, so it shows "—".
    var displayedPressure: MemoryPressure? { status == .unavailable ? nil : pressure }
    /// The paging rates views should display: `nil` when data is unavailable, so they show "—".
    var displayedPageRates: PageRates? { status == .unavailable ? nil : pageRates }

    /// Loading until the first process sample; unavailable only after a failed read.
    var processesLoadState: LoadState { LoadState(status: status, hasData: hasProcessSample) }

    /// Keeps a sample from starting while another is still reading.
    @ObservationIgnored private var gate = SampleGate()
    @ObservationIgnored private let reader: any MemoryReading
    @ObservationIgnored private var lastTimestamp: ContinuousClock.Instant?
    /// The last snapshot's statistics, to measure paging against; dropped by `reset()`.
    @ObservationIgnored private var lastStatistics: VMStatistics?
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private let logger = Log.logger(category: "memory")

    /// Creates a model reading from `reader`, keeping `historyCapacity` samples for the graphs.
    public init(reader: any MemoryReading, historyCapacity: Int = 600) {
        self.reader = reader
        self.history = RingBuffer(capacity: historyCapacity)
        self.usageHistory = RingBuffer(capacity: historyCapacity)
    }

    /// Whether a previous sample exists to measure the page rates from.
    var hasBaseline: Bool { lastStatistics != nil }

    /// Clears the failure count, process flag and paging baseline when sampling resumes
    /// after a pause. The last values stay visible until the next sample.
    public func reset() {
        lastStatistics = nil
        consecutiveFailures = 0
        hasProcessSample = false
    }

    /// Reads a new list in place of the kept one, which stays until it is here.
    public func readProcessesAgain() {
        holdsProcesses = false
    }

    /// Takes one sample and updates the published state.
    public func sample() async {
        guard gate.enter() else { return }
        repeat { await sampleOnce() } while gate.leave()
    }

    private func sampleOnce() async {
        let withProcesses = samplesProcesses
        switch await Self.read(from: reader, includeProcesses: withProcesses) {
        case .success(let snapshot):
            record(snapshot, withProcesses: withProcesses)
        case .failure(let error):
            recordFailure(error)
        }
    }

    /// Runs the (blocking) read on a background thread so the main actor stays responsive.
    private nonisolated static func read(
        from reader: any MemoryReading, includeProcesses: Bool
    ) async -> Result<MemorySnapshot, any Error> {
        await Task.detached(priority: .utility) {
            Result { try reader.read(includeProcesses: includeProcesses) }
        }.value
    }

    private func record(_ snapshot: MemorySnapshot, withProcesses: Bool) {
        // A read that finished out of order (or at the same instant) is older than what's shown.
        if let lastTimestamp, snapshot.timestamp <= lastTimestamp { return }
        if let lastStatistics, let lastTimestamp {
            let seconds = (snapshot.timestamp - lastTimestamp) / .seconds(1)
            pageRates = MemoryFeature.pageRates(from: lastStatistics, to: snapshot.statistics, seconds: seconds)
        }
        lastTimestamp = snapshot.timestamp
        lastStatistics = snapshot.statistics
        let current = memoryUsage(
            from: snapshot.statistics, physicalBytes: snapshot.physicalBytes,
            countsInactiveAsFree: countsInactiveAsFree)
        usage = current
        swap = snapshot.swap
        pressure = snapshot.pressure
        history.append(current.usedFraction)
        usageHistory.append(current)
        sampleStamp += 1
        if !readsProcessesOnce || (withProcesses && !holdsProcesses) {
            topProcesses = MemoryFeature.topProcesses(
                snapshot.processes, owners: snapshot.owners, groupsByApp: groupsProcesses, limit: processLimit)
        }
        if withProcesses && includeProcesses {
            hasProcessSample = true
            holdsProcesses = readsProcessesOnce
        }
        consecutiveFailures = 0
        if status != .ok {
            logger.info("Memory readings available")
        }
        status = .ok
    }

    /// Keeps the last good values, so the UI shows them as stale rather than blanking.
    /// Logs only when the status changes, not on every failing tick.
    private func recordFailure(_ error: any Error) {
        consecutiveFailures += 1
        let neverSucceeded = usage == nil
        let newStatus: SampleStatus =
            neverSucceeded || consecutiveFailures >= Self.failuresUntilUnavailable ? .unavailable : .stale
        if newStatus != status {
            logger.error(
                """
                Memory read failed, now \(String(describing: newStatus), privacy: .public): \
                \(String(describing: error), privacy: .public)
                """
            )
        }
        status = newStatus
    }
}
