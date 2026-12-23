import GaugeCore
import Observation
import SystemKit

/// Observable GPU state shared by the menu bar label and the dropdown.
@MainActor
@Observable
public final class GPUModel {
    /// The latest statistics; `nil` until one is read and after a failed read, so nothing
    /// old shows as current.
    public private(set) var statistics: GPUStatistics?
    /// Recent utilisation fractions, oldest first.
    public private(set) var history: RingBuffer<Double>
    /// `.stale` before the first read, `.unavailable` after a failed one.
    public private(set) var status: SampleStatus = .stale
    /// Counts stored readings, so history can report each one once.
    @ObservationIgnored private(set) var sampleStamp = 0

    /// Keeps a sample from starting while another is still reading.
    @ObservationIgnored private var gate = SampleGate()
    /// Counts ``clear()``s, so a read started before one is dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let reader: any GPUReading

    /// Creates a model reading from `reader`, keeping `historyCapacity` samples for the graph.
    public init(reader: any GPUReading, historyCapacity: Int = 600) {
        self.reader = reader
        self.history = RingBuffer(capacity: historyCapacity)
    }

    /// Loading until the first reading arrives; unavailable after a failed one.
    var loadState: LoadState { LoadState(status: status, hasData: statistics != nil) }

    /// Forgets the last reading, so it isn't shown once reading has stopped. The history stays.
    func clear() {
        generation += 1
        statistics = nil
        status = .stale
    }

    /// Takes one reading off the main actor, as it may block briefly.
    public func sample() async {
        guard gate.enter() else { return }
        repeat { await sampleOnce() } while gate.leave()
    }

    private func sampleOnce() async {
        let reader = self.reader
        let started = generation
        let read = await Task.detached(priority: .utility) { reader.read() }.value
        guard started == generation else { return }
        statistics = read
        if let statistics {
            history.append(statistics.deviceUtilization)
            sampleStamp += 1
        }
        status = statistics == nil ? .unavailable : .ok
    }
}
