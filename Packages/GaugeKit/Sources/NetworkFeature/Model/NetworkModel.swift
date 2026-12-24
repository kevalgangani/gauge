import GaugeCore
import Observation
import SystemKit

/// Observable network state shared by the menu bar label and the detail view.
///
/// Each `sample()` reads a new snapshot off the main actor and compares it with the
/// previous one. The first successful sample is only a baseline, so `usage` stays `nil`
/// until the second, though `latest` is set at once so addresses can show.
@MainActor
@Observable
public final class NetworkModel {
    /// Shortest interval worth measuring; a snapshot taken sooner (an immediate sample
    /// right after a tick) is dropped and the older one kept.
    static let minimumInterval: Duration = .milliseconds(250)
    /// The smallest scale the history chart uses, 1 MB/s, so idle traffic stays flat.
    public static let chartFloor: Double = 1_000_000

    /// Traffic over the most recent sampling interval; `nil` until two samples succeed.
    public private(set) var usage: NetworkUsage?
    /// Recent total download rates in bytes per second, oldest first.
    public private(set) var downloadHistory: RingBuffer<Double>
    /// Recent total upload rates in bytes per second, oldest first.
    public private(set) var uploadHistory: RingBuffer<Double>
    /// Bytes received since the app launched, while sampling. Not persisted, and kept by `reset()`.
    public private(set) var sessionReceived: UInt64 = 0
    /// Bytes sent since the app launched, while sampling. Not persisted, and kept by `reset()`.
    public private(set) var sessionSent: UInt64 = 0
    /// The most recent successful snapshot, including the baseline.
    public private(set) var latest: NetworkSnapshot? {
        didSet {
            if let latest, latest.ports != ports { ports = latest.ports }
        }
    }
    /// The Mac's adapters, as last read. They stay while nothing is read, for Settings.
    private(set) var ports: [HardwarePort] = []
    /// Health of the data: `.stale` before the first read and after a failed read,
    /// `.unavailable` after repeated failures or if the very first read fails.
    public private(set) var status: SampleStatus = .stale
    /// Counts the usages recorded so far, so history takes each sample once.
    public private(set) var sampleStamp = 0
    /// Whether to also read the Wi-Fi state (on while the detail view is open).
    public var includeWiFi = false

    /// The usage views should display: `nil` when data is unavailable, so they show "—".
    public var displayedUsage: NetworkUsage? { status == .unavailable ? nil : usage }

    /// The adapter the totals count, by BSD name, or `nil` to add up every Wi-Fi and Ethernet
    /// adapter (the default). Asked at each sample; see ``scopedUsage(_:to:)``.
    @ObservationIgnored var countedInterface: @MainActor () -> String? = { nil }

    /// Called with each snapshot stored in ``latest``, so the monitor can notice a network change.
    @ObservationIgnored var onSnapshot: (@MainActor (NetworkSnapshot) -> Void)?

    /// Keeps a sample from starting while another is still reading.
    @ObservationIgnored private var gate = SampleGate()
    @ObservationIgnored private let reader: any NetworkReading
    @ObservationIgnored private var previous: NetworkSnapshot?
    @ObservationIgnored private var failures = FailureCounter(category: "network", subject: "Network")

    /// Creates a model reading from `reader`, keeping `historyCapacity` samples for the graph.
    public init(reader: any NetworkReading, historyCapacity: Int = 600) {
        self.reader = reader
        self.downloadHistory = RingBuffer(capacity: historyCapacity)
        self.uploadHistory = RingBuffer(capacity: historyCapacity)
    }

    /// Whether a previous snapshot exists to compare the next sample with.
    var hasBaseline: Bool { previous != nil }

    /// Forgets the previous snapshot, so the next sample is only a new baseline.
    ///
    /// Call it when sampling resumes after a pause, so traffic during the pause isn't
    /// averaged into one rate. Session totals and the last values stay.
    public func reset() {
        previous = nil
        failures.reset()
    }

    /// Forgets the last readings, so they aren't shown once reading has stopped. The histories and the
    /// session's totals stay.
    func clear() {
        gate.drop()
        reset()
        usage = nil
        latest = nil
        status = .stale
    }

    /// Takes one sample and updates the published state.
    public func sample() async {
        guard gate.enter() else { return }
        repeat { await sampleOnce() } while gate.leave()
    }

    private func sampleOnce() async {
        let drops = gate.drops
        let read = await readInBackground { [reader, includeWiFi] in try reader.read(includeWiFi: includeWiFi) }
        guard drops == gate.drops else { return }
        switch read {
        case .success(let snapshot):
            record(snapshot)
        case .failure(let error):
            // The last values stay for two failed reads, drawn as before.
            status = failures.failure(error, hasValue: previous != nil || usage != nil)
            // Or the rates from before would come back with the first good read, which is only a baseline.
            if status == .unavailable { usage = nil }
        }
    }

    private func record(_ snapshot: NetworkSnapshot) {
        if let previous {
            // Out of order, simultaneous or too soon: no interval worth measuring. A
            // too-soon snapshot still carries fresh Wi-Fi state for the dropdown.
            let interval = snapshot.timestamp - previous.timestamp
            guard interval >= Self.minimumInterval,
                let usage = networkUsage(from: previous, to: snapshot).map({ scopedUsage($0, to: countedInterface()) })
            else {
                if interval >= .zero {
                    latest = snapshot
                    onSnapshot?(snapshot)
                }
                return
            }
            self.usage = usage
            sampleStamp += 1
            downloadHistory.append(usage.download)
            uploadHistory.append(usage.upload)
            sessionReceived += usage.receivedBytes
            sessionSent += usage.sentBytes
        }
        previous = snapshot
        latest = snapshot
        status = failures.success()
        onSnapshot?(snapshot)
    }
}
