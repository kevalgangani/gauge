import GaugeCore
import Observation
import SystemKit

/// Observable GPU state shared by the menu bar label and the dropdown.
@MainActor
@Observable
public final class GPUModel {
    /// The latest statistics; `nil` until one is read. They stay for two failed reads.
    public private(set) var statistics: GPUStatistics?
    /// The last statistics read, also while nothing is current. What the chip is called and which
    /// figures it reports don't change, so the dropdown has its rows before their values.
    private(set) var known: GPUStatistics?
    /// Recent utilisation fractions, oldest first.
    public private(set) var history: RingBuffer<Double>
    /// Health of the data: `.stale` before the first read and after a failed read,
    /// `.unavailable` after repeated failures or if the very first read fails.
    public private(set) var status: SampleStatus = .stale
    /// Counts stored readings, so history can report each one once.
    @ObservationIgnored private(set) var sampleStamp = 0

    /// Keeps a sample from starting while another is still reading.
    @ObservationIgnored private var gate = SampleGate()
    @ObservationIgnored private var failures = FailureCounter(category: "gpu", subject: "GPU")
    @ObservationIgnored private let reader: any GPUReading

    /// Creates a model reading from `reader`, keeping `historyCapacity` samples for the graph.
    /// `known` is what the reader has answered before, if anything.
    public init(reader: any GPUReading, known: GPUStatistics? = nil, historyCapacity: Int = 600) {
        self.reader = reader
        self.known = known
        self.history = RingBuffer(capacity: historyCapacity)
    }

    /// Loading until the first reading arrives; unavailable only after a failed one.
    var loadState: LoadState { LoadState(status: status, hasData: statistics != nil) }

    /// Keeps what a GPU says of itself, asked before it is sampled. It isn't a reading.
    func learn(_ answer: GPUStatistics) {
        known = answer
    }

    /// Forgets the last reading, so it isn't shown once reading has stopped. The history stays.
    func clear() {
        gate.drop()
        failures.reset()
        statistics = nil
        status = .stale
    }

    /// Counts failed reads anew, when sampling resumes after a pause.
    func resetFailures() { failures.reset() }

    /// Takes one reading off the main actor, as it may block briefly.
    public func sample() async {
        guard gate.enter() else { return }
        repeat { await sampleOnce() } while gate.leave()
    }

    private func sampleOnce() async {
        let reader = self.reader
        let drops = gate.drops
        let read = await Task.detached(priority: .utility) { reader.read() }.value
        guard drops == gate.drops else { return }
        if let read {
            statistics = read
            known = read
            history.append(read.deviceUtilization)
            sampleStamp += 1
            status = failures.success()
        } else {
            status = failures.failure(SystemKitError.valueMissing("GPU statistics"), hasValue: statistics != nil)
            if status == .unavailable { statistics = nil }
        }
    }
}
