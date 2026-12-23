import Foundation
import GaugeCore
import Observation
import SystemKit
import os

/// Observable CPU state shared by the menu bar label and the detail view.
///
/// Each `sample()` reads a new snapshot off the main actor and compares it with the
/// previous one. The first successful sample is only a baseline, so `load` stays `nil`
/// until the second.
@MainActor
@Observable
public final class CPUModel {
    /// Consecutive failed reads after which data is reported as unavailable.
    static let failuresUntilUnavailable = 3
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
    /// The GPU's latest statistics; `nil` until one is read, when the last sample didn't read
    /// the GPU (see ``readsGPU``) or its read failed, and without a GPU reader.
    public private(set) var gpu: GPUStatistics?
    /// Recent GPU utilisation fractions, oldest first, one per stored load; same capacity as `history`.
    public private(set) var gpuHistory: RingBuffer<Double>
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
            if includeProcesses && !oldValue { hasProcessSample = false }
        }
    }
    /// `true` once a sample taken with `includeProcesses` on has been compared with a baseline
    /// that was also read with processes, so an empty `topProcesses` then means "nothing to
    /// show" rather than "not here yet".
    /// Cleared when process sampling is switched on and by `reset()`.
    public private(set) var hasProcessSample = false
    /// How many of the busiest rows each sample keeps in `topProcesses`.
    @ObservationIgnored var processLimit = 5
    /// Whether `topProcesses` has one row per app, its helpers added in, or one per process.
    @ObservationIgnored var groupsProcesses = true
    /// Whether the next sample reads the GPU, asked at each sample; reading it costs an IOKit
    /// lookup, so the monitor turns it off while nothing shows the GPU.
    @ObservationIgnored var readsGPU: @MainActor () -> Bool = { true }

    /// The load views should display: `nil` when data is unavailable, so they show "—".
    /// Loading until the first process sample after a baseline; unavailable only after a failed read.
    var processesLoadState: LoadState { LoadState(status: status, hasData: hasProcessSample) }

    var displayedLoad: CPULoad? { status == .unavailable ? nil : load }

    /// The load averages views should display: `nil` when data is unavailable, so they show "—".
    var displayedLoadAverage: LoadAverage? { status == .unavailable ? nil : loadAverage }

    /// The GPU statistics views should display: `nil` when data is unavailable, so they show "—".
    var displayedGPU: GPUStatistics? { status == .unavailable ? nil : gpu }

    /// Keeps a sample from starting while another is still reading.
    @ObservationIgnored private var gate = SampleGate()
    @ObservationIgnored private let reader: any CPUReading
    @ObservationIgnored private let gpuReader: (any GPUReading)?
    @ObservationIgnored private var previous: CPUSnapshot?
    /// Whether `previous` was read with processes. Ticks while the popover is closed read
    /// none, and a process list compared with such a baseline is empty, not "nothing busy".
    @ObservationIgnored private var previousIncludedProcesses = false
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private let logger = Log.logger(category: "cpu")

    /// Creates a model reading from `reader` (and GPU utilisation from `gpuReader`, if any),
    /// keeping `historyCapacity` samples for the graph.
    public init(
        reader: any CPUReading, gpuReader: (any GPUReading)? = nil, topology: CPUTopology = .current(),
        historyCapacity: Int = 600
    ) {
        self.reader = reader
        self.gpuReader = gpuReader
        self.gpuHistory = RingBuffer(capacity: historyCapacity)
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
        consecutiveFailures = 0
        hasProcessSample = false
    }

    /// Takes one sample and updates the published state.
    public func sample() async {
        guard gate.enter() else { return }
        repeat { await sampleOnce() } while gate.leave()
    }

    private func sampleOnce() async {
        let withProcesses = includeProcesses
        let (result, gpuStatistics) = await Self.read(
            from: reader, gpuReader: readsGPU() ? gpuReader : nil, includeProcesses: withProcesses)
        switch result {
        case .success(let snapshot):
            record(snapshot, gpu: gpuStatistics, withProcesses: withProcesses)
        case .failure(let error):
            recordFailure(error)
        }
    }

    /// Runs the (blocking) reads on a background thread so the main actor stays responsive.
    /// A GPU without statistics doesn't fail the CPU read.
    private nonisolated static func read(
        from reader: any CPUReading, gpuReader: (any GPUReading)?, includeProcesses: Bool
    ) async -> (Result<CPUSnapshot, any Error>, GPUStatistics?) {
        await Task.detached(priority: .utility) {
            (Result { try reader.read(includeProcesses: includeProcesses) }, gpuReader?.read())
        }.value
    }

    private func record(_ snapshot: CPUSnapshot, gpu gpuStatistics: GPUStatistics?, withProcesses: Bool) {
        // Load averages and GPU utilisation need no baseline: show them from the first read.
        // A GPU not read or not answering shows nothing rather than an old value.
        if let average = snapshot.loadAverage { loadAverage = average }
        gpu = gpuStatistics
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
            if let average = snapshot.loadAverage { loadAverageHistory.append(average) }
            if let gpuStatistics { gpuHistory.append(gpuStatistics.deviceUtilization) }
            sampleStamp += 1
            topProcesses = usage.processes
            if withProcesses && previousIncludedProcesses { hasProcessSample = true }
        }
        keepAsBaseline(snapshot, withProcesses: withProcesses)
        consecutiveFailures = 0
        if status != .ok {
            logger.info("CPU readings available")
        }
        status = .ok
    }

    private func keepAsBaseline(_ snapshot: CPUSnapshot, withProcesses: Bool) {
        previous = snapshot
        previousIncludedProcesses = withProcesses
    }

    /// Keeps the last good values, so the UI shows them as stale rather than blanking.
    /// Logs only when the status changes, not on every failing tick.
    private func recordFailure(_ error: any Error) {
        consecutiveFailures += 1
        let neverSucceeded = previous == nil
        let newStatus: SampleStatus =
            neverSucceeded || consecutiveFailures >= Self.failuresUntilUnavailable ? .unavailable : .stale
        if newStatus != status {
            logger.error(
                """
                CPU read failed, now \(String(describing: newStatus), privacy: .public): \
                \(String(describing: error), privacy: .public)
                """
            )
        }
        status = newStatus
    }
}
