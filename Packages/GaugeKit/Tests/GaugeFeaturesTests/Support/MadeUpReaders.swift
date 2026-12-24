import Foundation
import GaugeCore
import SystemKit
import os

@testable import BatteryFeature
@testable import BluetoothFeature
@testable import CPUFeature
@testable import DiskFeature
@testable import GPUFeature
@testable import KeepAwakeFeature
@testable import MemoryFeature
@testable import NetworkFeature
@testable import SensorsFeature

/// Answers every read with the next of its values, and once they are used up with the last. Without any
/// it fails.
struct Readings<Value: Sendable>: Sendable {
    struct Failure: Error {}
    private let values: OSAllocatedUnfairLock<[Value]>

    init(_ values: [Value]) { self.values = OSAllocatedUnfairLock(initialState: values) }

    func next() throws -> Value {
        let next = values.withLock { $0.count > 1 ? $0.removeFirst() : $0.first }
        guard let next else { throw Failure() }
        return next
    }
}

struct MadeUpCPU: CPUReading {
    let readings: Readings<CPUSnapshot>
    func read(includeProcesses: Bool) throws -> CPUSnapshot { try readings.next() }
}

/// The module asks once at the start whether there is a GPU, so it has a reading for that too.
struct MadeUpGPU: GPUReading {
    let readings: Readings<GPUStatistics?>
    func read() -> GPUStatistics? { (try? readings.next()) ?? nil }
}

struct MadeUpMemory: MemoryReading {
    let readings: Readings<MemorySnapshot>
    func read(includeProcesses: Bool) throws -> MemorySnapshot { try readings.next() }
}

struct MadeUpSensors: SensorReading {
    let readings: Readings<SensorSnapshot>
    func inventory() -> SensorInventory { SensorInventory(hasTemperatures: true, fanCount: 2) }
    func read(includeAll: Bool) throws -> SensorSnapshot { try readings.next() }
}

struct MadeUpDisks: DiskReading {
    let activity: Readings<DiskActivitySnapshot>
    let volumes: Readings<VolumesSnapshot>
    func readActivity() throws -> DiskActivitySnapshot { try activity.next() }
    func readVolumes(measuring uuids: Set<String>?) throws -> VolumesSnapshot { try volumes.next() }
    func readStartupVolume() throws -> VolumesSnapshot { try volumes.next() }
}

/// Disks that nothing ejects or mounts.
struct UntouchedDisks: VolumeActing {
    func unmount(mountPoint: String, ejectingDisk: Bool) async throws(VolumeActionError) {}
    func mount(bsdName: String) async throws(VolumeActionError) {}
}

struct MadeUpBattery: BatteryReading {
    let readings: Readings<BatterySnapshot>
    func hasBattery() -> Bool { true }
    func read() throws -> BatterySnapshot { try readings.next() }
}

struct MadeUpEnergy: EnergyReading {
    let readings: Readings<EnergySnapshot>
    func read() throws -> EnergySnapshot { try readings.next() }
}

struct MadeUpTraffic: NetworkReading {
    let readings: Readings<NetworkSnapshot>
    func read(includeWiFi: Bool) throws -> NetworkSnapshot { try readings.next() }
}

struct MadeUpNetworkProcesses: NetworkProcessReading {
    let readings: Readings<[ProcessTraffic]>
    func read() async throws -> [ProcessTraffic] { try readings.next() }
}

struct MadeUpConfiguration: NetworkConfigurationReading {
    let value: NetworkConfiguration
    func configuration() -> NetworkConfiguration { value }
    func wifiName() -> String? { "Home Wi-Fi" }
}

/// A network that never changes.
struct QuietNetwork: NetworkChangeWatching {
    func start(
        onConfigurationChange: @escaping @Sendable () -> Void, onReachabilityChange: @escaping @Sendable (Bool) -> Void
    ) -> Bool { true }
    func stop() {}
}

/// In place of the service on the internet, which no test asks.
struct NoPublicAddress: PublicAddressProviding {
    struct NotAsked: Error {}
    func lookUp(_ family: IPFamily) async throws -> PublicAddressInfo { throw NotAsked() }
}

/// Location allowed, without asking macOS.
@MainActor final class GivenLocation: LocationAccess {
    let isAuthorized = true
    let isDenied = false
    func requestAccess() {}
}

/// Two devices, as `system_profiler` reports them.
struct MadeUpDevices: DeviceBatteryReading {
    let hasDevices: Bool

    func hidBatteries() -> [HIDAccessoryBattery] {
        hasDevices ? [HIDAccessoryBattery(address: "00:81:2a:9c:7c:07", product: "Magic Mouse", percent: 50)] : []
    }

    func report() async -> Data? {
        let mouse = #"{"Magic Mouse":{"device_address":"00:81:2A:9C:7C:07","device_minorType":"Mouse"}}"#
        let buds =
            #"{"AirPods Pro":{"device_address":"A8:91:3D:11:22:33","device_minorType":"Headphones","#
            + #""device_batteryLevelLeft":"68%","device_batteryLevelRight":"67%"}}"#
        let connected = hasDevices ? "\(buds),\(mouse)" : ""
        return Data(
            #"{"SPBluetoothDataType":[{"device_connected":[\#(connected)],"device_not_connected":[]}]}"#.utf8)
    }
}

/// A time that stands still, on a Mac that is plugged in and that nobody else keeps awake.
@MainActor final class StillMac: KeepAwakeClock, KeepAwakePower, SleepPreventing {
    struct Nothing: KeepAwakeTask, SleepPrevention {
        func cancel() {}
        func release() {}
    }

    /// Wednesday 23 December 2026, 09:41 in Kolkata.
    static let date = Date(timeIntervalSince1970: 1_797_999_060)

    let now = ContinuousClock.now
    var date: Date { Self.date }

    func schedule(at instant: ContinuousClock.Instant, _ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask {
        Nothing()
    }
    func onWake(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask { Nothing() }
    func battery() -> KeepAwakeBattery? { KeepAwakeBattery(percent: 80, isInUse: false) }
    func onChange(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask { Nothing() }
    func prevent(_ kind: PowerAssertionKind) throws -> any SleepPrevention { Nothing() }
}
