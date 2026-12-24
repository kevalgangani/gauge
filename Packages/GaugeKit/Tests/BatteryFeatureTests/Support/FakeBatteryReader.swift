import BatteryFeature
import GaugeTestSupport
import SystemKit
import os

/// A reader that returns scripted results in order, then fails.
final class FakeBatteryReader: BatteryReading {
    private let script: ReadScript<BatterySnapshot>
    private let batteryPresent: Bool
    private let capacities: OSAllocatedUnfairLock<[Double?]>
    private let capacityReads = OSAllocatedUnfairLock(initialState: 0)

    /// - Parameter maximumCapacities: What macOS reports as the maximum capacity, one per
    ///   request; `nil`, or none left, for a request that fails.
    init(
        _ results: [Result<BatterySnapshot, any Error>], hasBattery: Bool = true, maximumCapacities: [Double?] = []
    ) {
        script = ReadScript(results)
        capacities = OSAllocatedUnfairLock(initialState: maximumCapacities)
        batteryPresent = hasBattery
    }

    /// How many reads have been attempted.
    var readCount: Int { script.readCount }

    /// How often macOS's maximum capacity has been asked for.
    var maximumCapacityReadCount: Int { capacityReads.withLock { $0 } }

    func hasBattery() -> Bool { batteryPresent }

    func maximumCapacity() async -> Double? {
        capacityReads.withLock { $0 += 1 }
        return capacities.withLock { $0.isEmpty ? nil : $0.removeFirst() }
    }

    func read() throws -> BatterySnapshot {
        try script.next()
    }
}

/// A snapshot with the maintainer's Mac16,5 values, charge and state overridable.
func batterySnapshot(
    charge: Double = 0.8, state: ChargingState = .discharging, isOnACPower: Bool? = nil, minutes: Int? = nil,
    systemWatts: Double? = nil
) -> BatterySnapshot {
    let onAC = isOnACPower ?? (state != .discharging)
    return BatterySnapshot(
        charge: charge, state: state, isOnACPower: onAC, minutesRemaining: minutes, condition: .normal,
        maximumCapacity: 0.89, cycleCount: 175,
        adapter: onAC ? PowerAdapterDetails(watts: 140, name: "140W USB-C Power Adapter") : nil,
        batteryWatts: nil, temperatureCelsius: nil, systemWatts: systemWatts)
}
