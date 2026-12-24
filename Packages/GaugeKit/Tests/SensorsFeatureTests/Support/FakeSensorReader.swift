import GaugeTestSupport
import SensorsFeature
import SystemKit
import os

/// A reader that reports a fixed inventory and returns scripted snapshots in order, then
/// fails once exhausted. All mutable state sits behind locks.
final class FakeSensorReader: SensorReading {
    private let fixedInventory: SensorInventory
    private let script: ReadScript<SensorSnapshot>
    private let includeAllLog = OSAllocatedUnfairLock<[Bool]>(initialState: [])

    init(
        inventory: SensorInventory = SensorInventory(hasTemperatures: true, fanCount: 2),
        _ results: [Result<SensorSnapshot, any Error>] = []
    ) {
        fixedInventory = inventory
        script = ReadScript(results)
    }

    /// The `includeAll` argument of every read so far.
    var includeAllRequests: [Bool] { includeAllLog.withLock { $0 } }

    /// How many reads have been attempted.
    var readCount: Int { includeAllRequests.count }

    func inventory() -> SensorInventory { fixedInventory }

    func read(includeAll: Bool) throws -> SensorSnapshot {
        includeAllLog.withLock { $0.append(includeAll) }
        return try script.next()
    }
}

/// A fixed reference time, so snapshot timestamps differ by exactly `at` seconds.
private let origin = ContinuousClock.Instant.now

/// A CPU sensor reading `celsius`.
func cpuSensor(_ celsius: Double, label: String = "CPU Die 1") -> Sensor {
    Sensor(id: "hid:\(label)", rawKey: label, source: .hid, label: label, category: .cpu, celsius: celsius)
}

/// A fan spinning at `rpm` between 1350 and 5777 rpm.
func fan(_ index: Int, rpm: Double) -> FanReading {
    FanReading(index: index, rpm: rpm, minimumRPM: 1350, maximumRPM: 5777)
}

/// A snapshot taken `at` seconds after a fixed origin.
func snapshot(sensors: [Sensor] = [], fans: [FanReading] = [], at seconds: Int) -> SensorSnapshot {
    SensorSnapshot(sensors: sensors, fans: fans, timestamp: origin + .seconds(seconds))
}
