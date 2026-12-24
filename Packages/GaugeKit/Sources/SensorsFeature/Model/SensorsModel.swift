import GaugeCore
import Observation
import SystemKit
import os

/// Observable sensor state shared by the menu bar items and the dropdown.
///
/// Each `sample()` reads a snapshot off the main actor. Temperatures are absolute, so,
/// unlike CPU load, the first successful sample already has values.
@MainActor
@Observable
public final class SensorsModel {
    /// Consecutive failed reads after which data is reported as unavailable.
    static let failuresUntilUnavailable = 3

    /// Every labelled sensor from the last successful read, in display order.
    public private(set) var sensors: [Sensor] = []
    /// Every fan from the last successful read.
    public private(set) var fans: [FanReading] = []
    /// The hottest CPU, GPU or SoC sensor from the last successful read.
    public private(set) var hottest: Sensor?
    /// Recent hottest temperatures in °C, oldest first.
    public private(set) var history: RingBuffer<Double>
    /// Recent fastest-fan speeds in rpm, oldest first.
    public private(set) var fanHistory: RingBuffer<Double>
    /// Recent averages of the CPU, GPU and SoC groups in °C, for the graph's lines.
    private var groupHistories: [SensorCategory: RingBuffer<Double>] = [:]
    /// Recent speeds of each fan in rpm, oldest first, keyed by fan index.
    private var fanHistories: [Int: RingBuffer<Double>] = [:]
    /// Health of the data: `.stale` before the first read and after a failed read,
    /// `.unavailable` after repeated failures or if the very first read fails.
    public private(set) var status: SampleStatus = .stale
    /// Whether to read every sensor rather than only the menu bar's (on while the dropdown is open).
    public var includeAll = false
    /// Counts successful samples, so history reports each one once.
    @ObservationIgnored public private(set) var sampleStamp = 0

    /// Keeps a sample from starting while another is still reading.
    @ObservationIgnored private var gate = SampleGate()
    @ObservationIgnored private let reader: any SensorReading
    @ObservationIgnored private let historyCapacity: Int
    @ObservationIgnored private var lastTimestamp: ContinuousClock.Instant?
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private let logger = Log.logger(category: "sensors")

    /// Creates a model reading from `reader`, keeping `historyCapacity` samples for the graphs.
    public init(reader: any SensorReading, historyCapacity: Int = 600) {
        self.reader = reader
        self.historyCapacity = historyCapacity
        self.history = RingBuffer(capacity: historyCapacity)
        self.fanHistory = RingBuffer(capacity: historyCapacity)
    }

    /// Recent speeds of the fan at `index` in rpm, oldest first; empty for a fan never read.
    func fanSamples(index: Int) -> [Double] { fanHistories[index]?.elements ?? [] }

    /// Recent averages of the group `category` in °C, oldest first; empty for one not recorded.
    func samples(of category: SensorCategory) -> [Double] { groupHistories[category]?.elements ?? [] }

    /// The hottest sensor views should show: `nil` when data is unavailable, so they show "—".
    var displayedHottest: Sensor? { status == .unavailable ? nil : hottest }

    /// The fastest fan views should show: `nil` when data is unavailable.
    var displayedFastestFan: FanReading? { status == .unavailable ? nil : fastestFan(fans) }

    /// The groups of sensors views should show, none hidden: empty when data is unavailable.
    var displayedGroups: [SensorGroup] { status == .unavailable ? [] : sensorGroups(sensors, hidden: []) }

    /// The fans views should show: empty when data is unavailable.
    var displayedFans: [FanReading] { status == .unavailable ? [] : fans }

    /// Loading until any sensor or fan arrives; unavailable only after failed reads. Any
    /// data counts, so a Mac with no CPU, GPU or SoC sensor shows "—" rather than a spinner.
    var loadState: LoadState { LoadState(status: status, hasData: !sensors.isEmpty || !fans.isEmpty) }

    /// Takes one sample and updates the published state.
    public func sample() async {
        guard gate.enter() else { return }
        repeat { await sampleOnce() } while gate.leave()
    }

    private func sampleOnce() async {
        switch await Self.read(from: reader, includeAll: includeAll) {
        case .success(let snapshot):
            record(snapshot)
        case .failure(let error):
            recordFailure(error)
        }
    }

    /// Runs the (blocking) read on a background thread so the main actor stays responsive.
    private nonisolated static func read(
        from reader: any SensorReading, includeAll: Bool
    ) async -> Result<SensorSnapshot, any Error> {
        await Task.detached(priority: .utility) {
            Result { try reader.read(includeAll: includeAll) }
        }.value
    }

    private func record(_ snapshot: SensorSnapshot) {
        // A read that finished out of order would put older values over newer ones.
        if let lastTimestamp, snapshot.timestamp <= lastTimestamp { return }
        lastTimestamp = snapshot.timestamp
        sensors = snapshot.sensors
        fans = snapshot.fans
        hottest = hottestSensor(snapshot.sensors)
        if let hottest { history.append(hottest.celsius) }
        if let fastest = fastestFan(snapshot.fans) { fanHistory.append(fastest.rpm) }
        recordFanSamples(snapshot.fans)
        recordGroupSamples(snapshot.sensors)
        sampleStamp += 1
        consecutiveFailures = 0
        if status != .ok {
            logger.info("Sensor readings available")
        }
        status = .ok
    }

    /// Appends each fan's speed to its own history, for the Fans dropdown's graph, and
    /// drops the history of fans no longer reported.
    private func recordFanSamples(_ fans: [FanReading]) {
        let reported = Set(fans.map(\.index))
        for index in fanHistories.keys where !reported.contains(index) {
            fanHistories[index] = nil
        }
        for fan in fans {
            fanHistories[fan.index, default: RingBuffer(capacity: historyCapacity)].append(fan.rpm)
        }
    }

    /// Appends each group's average to its own history, for the groups the graph can show: those
    /// read with the dropdown closed too.
    private func recordGroupSamples(_ sensors: [Sensor]) {
        for group in sensorGroups(sensors, hidden: [])
        where SensorCategory.hottestCategories.contains(group.category) {
            groupHistories[group.category, default: RingBuffer(capacity: historyCapacity)]
                .append(group.averageCelsius)
        }
    }

    /// Keeps the last good values, so the UI shows them as stale rather than blanking.
    /// Logs only when the status changes, not on every failing tick.
    private func recordFailure(_ error: any Error) {
        consecutiveFailures += 1
        let neverSucceeded = lastTimestamp == nil
        let newStatus: SampleStatus =
            neverSucceeded || consecutiveFailures >= Self.failuresUntilUnavailable ? .unavailable : .stale
        if newStatus != status {
            logger.error(
                """
                Sensor read failed, now \(String(describing: newStatus), privacy: .public): \
                \(String(describing: error), privacy: .public)
                """
            )
        }
        status = newStatus
    }
}
