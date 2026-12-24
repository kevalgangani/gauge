import GaugeCore
import Observation
import SystemKit

/// Observable memory state shared by the menu bar label and the detail view.
///
/// Memory figures are instantaneous, so unlike CPU there is no baseline: the first
/// successful sample is shown right away.
@MainActor
@Observable
public final class MemoryModel {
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
                processReading.readAgain()
            }
        }
    }
    /// Who the processes are read for, and whether the one list a picture needs is here.
    @ObservationIgnored var processReading = ProcessListReading()
    /// Whether the next sample reads the processes.
    var samplesProcesses: Bool { includeProcesses && processReading.needsList }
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
    @ObservationIgnored private var failures = FailureCounter(category: "memory", subject: "Memory")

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
        failures.reset()
        hasProcessSample = false
    }

    /// Forgets the last readings, so they aren't shown once reading has stopped. The histories stay.
    func clear() {
        gate.drop()
        reset()
        usage = nil
        swap = nil
        pressure = nil
        pageRates = nil
        topProcesses = []
        status = .stale
    }

    /// Takes one sample and updates the published state.
    public func sample() async {
        guard gate.enter() else { return }
        repeat { await sampleOnce() } while gate.leave()
    }

    private func sampleOnce() async {
        let withProcesses = samplesProcesses
        let drops = gate.drops
        let read = await readInBackground { [reader] in try reader.read(includeProcesses: withProcesses) }
        guard drops == gate.drops else { return }
        switch read {
        case .success(let snapshot):
            record(snapshot, withProcesses: withProcesses)
        case .failure(let error):
            // The last values stay for two failed reads, drawn as before.
            status = failures.failure(error, hasValue: usage != nil)
        }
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
        // While the list is wanted, a read without processes, such as one under way as a dropdown
        // opened beside the picture, leaves it as it is.
        if withProcesses || !includeProcesses {
            topProcesses = MemoryFeature.topProcesses(
                snapshot.processes, owners: snapshot.owners, groupsByApp: groupsProcesses, limit: processLimit)
        }
        if withProcesses && includeProcesses {
            hasProcessSample = true
            processReading.received()
        }
        status = failures.success()
    }
}
