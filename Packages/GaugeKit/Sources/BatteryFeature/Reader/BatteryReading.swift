import GaugeCore
import SystemKit
import os

/// What the battery is doing right now.
public enum ChargingState: Sendable, Equatable {
    /// On external power and charging.
    case charging
    /// Running on battery power.
    case discharging
    /// On external power but holding its charge (for example, optimized charging).
    case notCharging
    /// On external power and full.
    case charged
}

/// The battery's health, in System Settings' terms.
public enum BatteryCondition: Sendable, Equatable {
    /// Working normally.
    case normal
    /// The system recommends having the battery serviced.
    case serviceRecommended
}

/// Everything the Battery feature shows, captured at one instant.
public struct BatterySnapshot: Sendable, Equatable {
    /// Charge as a 0...1 fraction.
    public let charge: Double
    /// Whether the battery is charging, discharging, holding or full.
    public let state: ChargingState
    /// Whether the Mac draws from an external power source.
    public let isOnACPower: Bool
    /// Minutes until full while charging, until empty while discharging; `nil` otherwise or while unknown.
    public let minutesRemaining: Int?
    /// The battery's health condition.
    public let condition: BatteryCondition
    /// Full-charge capacity as a 0...1 fraction of design capacity, worked out from the
    /// battery's registry: shown only while macOS's own figure isn't known (see
    /// ``BatteryReading/maximumCapacity()``).
    public let maximumCapacity: Double?
    /// Charge cycles completed.
    public let cycleCount: Int?
    /// The connected power adapter; `nil` on battery power.
    public let adapter: PowerAdapterDetails?
    /// Power into the battery in watts: positive while charging, negative while discharging.
    public let batteryWatts: Double?
    /// Battery temperature in degrees Celsius.
    public let temperatureCelsius: Double?
    /// What the whole Mac draws, in watts, at the moment of the reading; `nil` when neither the
    /// SMC nor the registry gives a plausible figure.
    public let systemWatts: Double?
    /// What the battery holds at full charge today, in mAh.
    public let currentCapacity: Int?
    /// What it held when new, in mAh.
    public let designCapacity: Int?

    /// Creates a snapshot.
    public init(
        charge: Double, state: ChargingState, isOnACPower: Bool, minutesRemaining: Int?,
        condition: BatteryCondition, maximumCapacity: Double?, cycleCount: Int?, adapter: PowerAdapterDetails?,
        batteryWatts: Double?, temperatureCelsius: Double?, systemWatts: Double? = nil, currentCapacity: Int? = nil,
        designCapacity: Int? = nil
    ) {
        self.charge = charge
        self.state = state
        self.isOnACPower = isOnACPower
        self.minutesRemaining = minutesRemaining
        self.condition = condition
        self.maximumCapacity = maximumCapacity
        self.cycleCount = cycleCount
        self.adapter = adapter
        self.batteryWatts = batteryWatts
        self.temperatureCelsius = temperatureCelsius
        self.systemWatts = systemWatts
        self.currentCapacity = currentCapacity
        self.designCapacity = designCapacity
    }
}

/// A source of battery snapshots.
///
/// The model talks to this protocol rather than to `SystemKit` directly, so tests can
/// substitute a scripted reader. Implementations may block; callers run them off the main actor.
public protocol BatteryReading: Sendable {
    /// Whether this Mac has an internal battery at all.
    func hasBattery() -> Bool
    /// Captures the battery's current state.
    func read() throws -> BatterySnapshot
    /// The maximum capacity macOS itself shows, as a 0...1 fraction, or `nil` when it can't
    /// be read. Costs a child process, so it is asked for rarely, not on every sample.
    func maximumCapacity() async -> Double?
}

extension BatteryReading {
    /// No figure from macOS: the snapshot's own is shown.
    public func maximumCapacity() async -> Double? { nil }
}

/// Reads the live battery through `SystemKit`.
public final class SystemBatteryReader: BatteryReading {

    private static let logger = Log.logger(category: "battery")

    /// The SMC, for what the whole Mac draws and the temperature fallback: opened by the first
    /// read of a battery, so a Mac without one never opens it; `nil` where it can't be opened.
    private let smc = OSAllocatedUnfairLock(initialState: RetryingOpen<SMCConnection>())
    /// Logs once when the battery registry starts or stops failing.
    private let registryLog = FailureTransitionLog(category: "battery", subject: "Battery registry")

    /// Creates a reader. It opens nothing until the first read.
    public init() {}

    /// Whether the SMC has been opened (or an attempt made); for tests.
    var hasOpenedSMC: Bool { smc.withLock { $0.hasTried } }

    /// Whether the power-source API reports an internal battery.
    public func hasBattery() -> Bool {
        PowerSources.internalBattery() != nil
    }

    /// Combines the power-source status, the battery registry, the adapter, what the whole Mac
    /// draws by the SMC and, when the registry has no temperature, the SMC's battery sensor.
    ///
    /// The draw is read every time, also while no dropdown shows it: it takes 0.2 ms, nearly
    /// all of it waiting (0.02 ms of processor time, on an M4 Max), beside 0.4 ms for the rest,
    /// and the average the Power tile shows is then ready when the dropdown opens.
    /// - Throws: `SystemKitError.serviceNotFound("InternalBattery")` when there is no battery,
    ///   and `SystemKitError.valueMissing("MaxCapacity")` when its maximum capacity is unknown.
    public func read() throws -> BatterySnapshot {
        guard let status = PowerSources.internalBattery() else {
            throw SystemKitError.serviceNotFound("InternalBattery")
        }
        // Without a maximum there is no charge to show; failing keeps the last one, not 0%.
        guard status.maxCapacity > 0 else { throw SystemKitError.valueMissing("MaxCapacity") }
        let battery = registryLog.value { try SmartBattery.read() }
        let adapter = status.isOnACPower ? PowerSources.adapter() : nil
        let smc = smcConnection()
        let smcTemperature =
            battery?.temperatureCelsius == nil ? smc.flatMap { SmartBattery.smcTemperature($0) } : nil
        return makeSnapshot(
            status: status, battery: battery, adapter: adapter, smcTemperature: smcTemperature,
            smcSystemWatts: smc.flatMap { SmartBattery.smcSystemWatts($0) })
    }

    /// The maximum capacity from System Information's power report, the figure System
    /// Settings shows.
    public func maximumCapacity() async -> Double? {
        do {
            return try await PowerReport.maximumCapacity()
        } catch {
            Self.logger.error("Power report failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// The SMC connection, opened on first use. If it can't be opened, it is tried again
    /// later (logging only the first failure).
    private func smcConnection() -> SMCConnection? {
        smc.withLock { state in
            let connection = state.get { try SMCConnection() }
            if state.didFirstFail, let error = state.lastError {
                Self.logger.error(
                    "SMC unavailable for battery readings: \(String(describing: error), privacy: .public)")
            }
            return connection
        }
    }
}
