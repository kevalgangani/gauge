import Foundation
import GaugeCore
import Observation
import SystemKit

/// Observable CPU state shared by the menu bar label and the detail view.
///
/// Each `sample()` reads a new snapshot off the main actor and compares it with the
/// previous one. The first successful sample is only a baseline, so `load` stays `nil`
/// until the second.
@MainActor
@Observable
public final class CPUModel {
    /// Shortest interval worth measuring. Kernel tick counters advance in coarse steps,
    /// so two reads a few milliseconds apart (an immediate sample right after a tick)
    /// would give a meaningless load; such a snapshot is dropped and the older one kept.
    static let minimumInterval: Duration = .milliseconds(250)

    /// Load over the most recent sampling interval; `nil` until two samples succeed.
    public private(set) var load: CPULoad?
    /// Recent total-load fractions, oldest first.
    public private(set) var history: RingBuffer<Double>
    /// Recent loads (total, per core, user and system), oldest first; same capacity as `history`.
    public private(set) var loadHistory: RingBuffer<CPULoad>
    /// The latest 1, 5 and 15 minute load averages; `nil` until one is read.
    public private(set) var loadAverage: LoadAverage?
    /// Recent load averages, oldest first, one per stored load; same capacity as `history`.
    public private(set) var loadAverageHistory: RingBuffer<LoadAverage>
    /// When the Mac last started; `nil` until it is read.
    public private(set) var bootTime: Date?
    /// Counts stored loads, so history can report each one once.
    @ObservationIgnored public private(set) var sampleStamp = 0
    /// The chip's core layout, used to group and colour cores.
    public let topology: CPUTopology
    /// The busiest apps or processes over the last interval, as shares of one core; empty
    /// unless `includeProcesses` is on.
    public private(set) var topProcesses: [ProcessListRow<Double>] = []
    /// Health of the data: `.stale` before the first read and after a failed read,
    /// `.unavailable` after repeated failures or if the very first read fails.
    public private(set) var status: SampleStatus = .stale
    /// Whether to also sample per-process CPU time (more expensive; on while the detail view is open).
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
    /// `true` once a sample taken with `includeProcesses` on has been compared with a baseline
    /// that was also read with processes, so an empty `topProcesses` then means "nothing to
    /// show" rather than "not here yet".
    /// Cleared when process sampling is switched on and by `reset()`.
    public private(set) var hasProcessSample = false
    /// How many of the busiest rows each sample keeps in `topProcesses`.
    @ObservationIgnored var processLimit = 5
    /// Whether `topProcesses` has one row per app, its helpers added in, or one per process.
    @ObservationIgnored var groupsProcesses = true
    /// Loading until the first process sample after a baseline; unavailable only after a failed read.
    var processesLoadState: LoadState { LoadState(status: status, hasData: hasProcessSample) }

    /// Loading until the first load arrives, as the first sample is only a baseline; unavailable
    /// only after a failed read.
    var loadState: LoadState { LoadState(status: status, hasData: load != nil) }

    /// Loading until the first read, which brings the load averages and the boot time.
    var loadAverageState: LoadState { LoadState(status: status, hasData: loadAverage != nil) }

    /// The load views should display: `nil` when data is unavailable, so they show "—".
    var displayedLoad: CPULoad? { status == .unavailable ? nil : load }

    /// The load averages views should display: `nil` when data is unavailable, so they show "—".
    var displayedLoadAverage: LoadAverage? { status == .unavailable ? nil : loadAverage }

    /// Keeps a sample from starting while another is still reading.
    @ObservationIgnored private var gate = SampleGate()
    @ObservationIgnored private let reader: any CPUReading
    @ObservationIgnored private var previous: CPUSnapshot?
    /// Whether `previous` was read with processes. Ticks while the popover is closed read
    /// none, and a process list compared with such a baseline is empty, not "nothing busy".
    @ObservationIgnored private var previousIncludedProcesses = false
    @ObservationIgnored private var failures = FailureCounter(category: "cpu", subject: "CPU")

    /// Creates a model reading from `reader`, keeping `historyCapacity` samples for the graph.
    public init(reader: any CPUReading, topology: CPUTopology = .current(), historyCapacity: Int = 600) {
        self.reader = reader
        self.topology = topology
        self.loadHistory = RingBuffer(capacity: historyCapacity)
        self.history = RingBuffer(capacity: historyCapacity)
        self.loadAverageHistory = RingBuffer(capacity: historyCapacity)
    }

    /// Whether a previous snapshot exists to compare the next sample with.
    var hasBaseline: Bool { previous != nil }

    /// Forgets the previous snapshot, so the next sample is only a new baseline.
    ///
    /// Call it when sampling resumes after a pause; otherwise the first load would be
    /// averaged over the whole pause. The last values stay visible until then.
    public func reset() {
        previous = nil
        previousIncludedProcesses = false
        failures.reset()
        hasProcessSample = false
    }

    /// Forgets the last readings, so they aren't shown once reading has stopped. The histories stay.
    func clear() {
        gate.drop()
        reset()
        forgetValues()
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
            status = failures.failure(error, hasValue: previous != nil || load != nil)
            if status == .unavailable { forgetValues() }
        }
    }

    private func record(_ snapshot: CPUSnapshot, withProcesses: Bool) {
        if let boot = snapshot.bootTime { bootTime = boot }
        if let previous {
            // A read that finished out of order (or at the same instant) has no valid
            // interval; comparing it would produce huge wrapped tick deltas. One taken
            // too soon after the previous read is too short to measure.
            let interval = snapshot.timestamp - previous.timestamp
            guard interval >= Self.minimumInterval else {
                // Too soon to measure (the popover's immediate sample right after a tick),
                // but it still gives the next tick a baseline with processes.
                if withProcesses && !previousIncludedProcesses && interval >= .zero {
                    keepAsBaseline(snapshot, withProcesses: withProcesses)
                }
                return
            }
            let usage = cpuUsage(
                from: previous, to: snapshot, processLimit: processLimit, groupsByApp: groupsProcesses)
            load = usage.load
            history.append(usage.load.total)
            loadHistory.append(usage.load)
            sampleStamp += 1
            let isComplete = withProcesses && previousIncludedProcesses
            // While the list is wanted only a complete one replaces it: a read without processes, or
            // without an earlier one to compare with, lists nothing.
            if isComplete || !includeProcesses { topProcesses = usage.processes }
            if isComplete {
                hasProcessSample = true
                processReading.received()
            }
        }
        // Load averages need no baseline: they are shown and drawn from the first read.
        if let average = snapshot.loadAverage {
            loadAverage = average
            loadAverageHistory.append(average)
        }
        keepAsBaseline(snapshot, withProcesses: withProcesses)
        status = failures.success()
    }

    /// Or the numbers from before would come back with the first good read, which is only a baseline.
    private func forgetValues() {
        load = nil
        loadAverage = nil
    }

    private func keepAsBaseline(_ snapshot: CPUSnapshot, withProcesses: Bool) {
        previous = snapshot
        previousIncludedProcesses = withProcesses
    }
}
