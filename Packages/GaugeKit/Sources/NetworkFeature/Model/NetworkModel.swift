import GaugeCore
import Observation
import SystemKit
import os

/// Observable network state shared by the menu bar label and the detail view.
///
/// Each `sample()` reads a new snapshot off the main actor and compares it with the
/// previous one. The first successful sample is only a baseline, so `usage` stays `nil`
/// until the second, though `latest` is set at once so addresses can show.
@MainActor
@Observable
public final class NetworkModel {
    /// Consecutive failed reads after which data is reported as unavailable.
    static let failuresUntilUnavailable = 3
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
    public private(set) var latest: NetworkSnapshot?
    /// Health of the data: `.stale` before the first read and after a failed read,
    /// `.unavailable` after repeated failures or if the very first read fails.
    public private(set) var status: SampleStatus = .stale
    /// Counts the usages recorded so far, so history takes each sample once.
    public private(set) var sampleStamp = 0
    /// Whether to also read the Wi-Fi state (on while the detail view is open).
    public var includeWiFi = false

    /// The usage views should display: `nil` when data is unavailable, so they show "—".
    public var displayedUsage: NetworkUsage? { status == .unavailable ? nil : usage }

    /// The scale for the history chart and meters: the largest rate in the history in
    /// either direction, but never below ``chartFloor``.
    public var chartPeak: Double {
        max(Self.chartFloor, downloadHistory.elements.max() ?? 0, uploadHistory.elements.max() ?? 0)
    }

    /// The adapter the totals count, by BSD name, or `nil` to add up every Wi-Fi and Ethernet
    /// adapter (the default). Asked at each sample; see ``scopedUsage(_:to:)``.
    @ObservationIgnored var countedInterface: @MainActor () -> String? = { nil }

    /// Called with each snapshot stored in ``latest``, so the monitor can notice a network change.
    @ObservationIgnored var onSnapshot: (@MainActor (NetworkSnapshot) -> Void)?

    /// Keeps a sample from starting while another is still reading.
    @ObservationIgnored private var gate = SampleGate()
    @ObservationIgnored private let reader: any NetworkReading
    @ObservationIgnored private var previous: NetworkSnapshot?
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private let logger = Log.logger(category: "network")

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
        consecutiveFailures = 0
    }

    /// Takes one sample and updates the published state.
    public func sample() async {
        guard gate.enter() else { return }
        repeat { await sampleOnce() } while gate.leave()
    }

    private func sampleOnce() async {
        switch await Self.read(from: reader, includeWiFi: includeWiFi) {
        case .success(let snapshot):
            record(snapshot)
        case .failure(let error):
            recordFailure(error)
        }
    }

    /// Runs the (blocking) read on a background thread so the main actor stays responsive.
    private nonisolated static func read(
        from reader: any NetworkReading, includeWiFi: Bool
    ) async -> Result<NetworkSnapshot, any Error> {
        await Task.detached(priority: .utility) {
            Result { try reader.read(includeWiFi: includeWiFi) }
        }.value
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
        consecutiveFailures = 0
        if status != .ok {
            logger.info("Network readings available")
        }
        status = .ok
        onSnapshot?(snapshot)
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
                Network read failed, now \(String(describing: newStatus), privacy: .public): \
                \(String(describing: error), privacy: .public)
                """
            )
        }
        status = newStatus
    }
}
