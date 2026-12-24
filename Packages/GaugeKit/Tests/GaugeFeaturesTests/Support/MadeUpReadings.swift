import Foundation
import GaugeCore

@testable import BatteryFeature
@testable import CPUFeature
@testable import DiskFeature
@testable import GPUFeature
@testable import MemoryFeature
@testable import NetworkFeature
@testable import SensorsFeature
@testable import SystemKit

/// Readings two seconds apart that end with those of the design's boards: CPU 24%, GPU 17%, memory 79% of
/// 36 GB, 62°C, 8.4 MB/s down, and a battery at 80% that charges.
struct MadeUpReadings {
    static let topology = CPUTopology(chipName: "Apple M4 Max", kinds: [(.efficiency, 4), (.performance, 10)])

    /// Whether memory is short, it is hot and the battery is low.
    let isStrained: Bool
    /// Whether no network adapter is connected.
    let isOffline: Bool
    /// How many there are, two at least: a rate needs two.
    let count: Int
    private let start = ContinuousClock.now

    /// How long ago the reading at `index` is, 0 being the last and 1 the first.
    private func age(_ index: Int) -> Double { Double(count - 1 - index) / Double(count - 1) }

    private func times<Value>(_ make: (_ time: ContinuousClock.Instant, _ busy: Double, _ index: Int) -> Value)
        -> [Value]
    {
        (0..<count).map { index in
            let age = age(index)
            // Two busy moments; the last reading is the board's.
            let peaks = 0.42 * exp(-pow((age - 0.72) / 0.08, 2)) + 0.5 * exp(-pow((age - 0.4) / 0.06, 2))
            let busy = age == 0 ? 0 : peaks + 0.02 * sin(age * 61)
            return make(start + .seconds(2 * index), max(busy, -0.02), index)
        }
    }

    // MARK: Processes

    /// The apps in every list, busiest first; a process's id is its place here.
    private static let apps = ["Xcode", "Safari", "Photos", "Music"]

    /// Where they are, for their icons and what can be done with them.
    private static let owners: ProcessOwners = {
        var processes: [Int32: ProcessOwners.Process] = [:]
        var owners: [String: ProcessOwners.App] = [:]
        for (index, name) in apps.enumerated() {
            let identity = ProcessIdentity(pid: Int32(index + 1), startedAt: 1)
            // Safari's place is a link, whose icon has an arrow.
            let path = URL(filePath: "/\(index < 2 ? "" : "System/")Applications/\(name).app")
                .resolvingSymlinksInPath().path()
            processes[identity.pid] = ProcessOwners.Process(
                identity: identity, executablePath: nil, appPath: path, mayQuit: true)
            owners[path] = ProcessOwners.App(
                name: name, mainPIDs: [identity.pid], showTargets: [identity], quitTargets: [identity])
        }
        return ProcessOwners(processes: processes, apps: owners)
    }()

    // MARK: CPU and GPU

    /// How busy each core is against the average: 1.75 over the efficiency cores and 0.7 over the others.
    private static let shares = [2.4, 1.9, 1.5, 1.2, 1.6, 1.3, 1, 0.8, 0.7, 0.5, 0.4, 0.3, 0.2, 0.2]

    /// What the busy moments leave in the load averages, the longer ones later and less.
    private func loadAverage(_ index: Int) -> LoadAverage {
        func peak(_ height: Double, at middle: Double, width: Double) -> Double {
            index == count - 1 ? 0 : height * exp(-pow((age(index) - middle) / width, 2))
        }
        return LoadAverage(
            oneMinute: 2.07 + peak(3.4, at: 0.68, width: 0.09) + peak(5, at: 0.36, width: 0.09),
            fiveMinutes: 2.56 + peak(1.9, at: 0.36, width: 0.14),
            fifteenMinutes: 2.81 + peak(0.5, at: 0.4, width: 0.16))
    }

    var cpu: [CPUSnapshot] {
        // 8% is the system's and 16% the user's, over all cores.
        var cores = Array(repeating: CPUTicks(user: 0, system: 0, idle: 0, nice: 0), count: 14)
        return times { time, busy, index in
            for core in cores.indices {
                let own = Self.shares[core]
                let user = min((0.16 + busy) * own, 0.65)
                let system = min((0.08 + busy / 4) * own, 0.3)
                cores[core].user += UInt32(user * 10_000)
                cores[core].system += UInt32(system * 10_000)
                cores[core].idle += UInt32((1 - user - system) * 10_000)
            }
            return CPUSnapshot(
                cores: cores,
                processes: zip(Self.apps, [1.42, 0.386, 0.213, 0.064]).enumerated().map { pid, process in
                    ProcessCPUTime(
                        pid: Int32(pid + 1), startedAt: 1, name: process.0,
                        cpuTimeNanos: UInt64(process.1 * 2e9) * UInt64(index))
                },
                owners: Self.owners, timestamp: time, loadAverage: loadAverage(index),
                bootTime: Date(timeIntervalSinceNow: -(4 * 86_400 + 18 * 3_600 + 12 * 60 + 30)))
        }
    }

    var gpu: [GPUStatistics?] {
        times { _, busy, _ in
            GPUStatistics(
                deviceUtilization: 0.17 + busy / 2, rendererUtilization: 0.16, tilerUtilization: 0.09,
                model: "Apple M4 Max", coreCount: 32)
        }
    }

    // MARK: Memory

    var memory: [MemorySnapshot] {
        let page = 16_384.0
        let total = 36 * 1_073_741_824.0
        func pages(_ share: Double) -> UInt64 { UInt64(share * total / page) }
        return times { time, busy, _ in
            let more = isStrained ? 0.15 : 0
            return MemorySnapshot(
                statistics: VMStatistics(
                    pageSize: UInt64(page), freePages: pages(0.05), wiredPages: pages(0.11),
                    internalPages: pages(0.44 - busy / 9), externalPages: pages(0.1), purgeablePages: 0,
                    compressorPages: pages(0.24 + more)),
                physicalBytes: UInt64(total), swap: SwapUsage(totalBytes: 4 << 30, usedBytes: isStrained ? 3 << 30 : 0),
                pressure: isStrained ? .warning : .normal,
                processes: zip(Self.apps, [6.42, 3.18, 1.94, 0.41]).enumerated().map {
                    ProcessMemoryFootprint(
                        pid: Int32($0.offset + 1), name: $0.element.0, bytes: UInt64($0.element.1 * 1_073_741_824))
                }, owners: Self.owners, timestamp: time)
        }
    }

    // MARK: Sensors

    var sensors: [SensorSnapshot] {
        times { time, busy, _ in
            let hottest = (isStrained ? 103 : 62) + busy * 20
            func sensor(_ key: String, _ label: String, _ category: SensorCategory, _ celsius: Double) -> Sensor {
                Sensor(id: "hid:\(key)", rawKey: key, source: .hid, label: label, category: category, celsius: celsius)
            }
            return SensorSnapshot(
                sensors: [
                    sensor("cpu", "CPU die", .cpu, hottest), sensor("cpu2", "CPU die 2", .cpu, hottest - 3),
                    sensor("cpu3", "CPU die 3", .cpu, hottest - 5), sensor("gpu", "GPU die", .gpu, hottest - 9),
                    sensor("gpu2", "GPU die 2", .gpu, hottest - 11), sensor("ram", "Memory", .memory, 47 + busy * 4),
                    sensor("ssd", "SSD 1", .storage, 38), sensor("battery", "Battery 1", .battery, 31.2),
                ],
                fans: [1_860.0, 1_994].enumerated().map {
                    FanReading(
                        index: $0.offset, rpm: $0.element + max(busy, 0) * 1_900 + (isStrained ? 3_000 : 0),
                        minimumRPM: 1_350, maximumRPM: 5_777)
                }, timestamp: time)
        }
    }

    // MARK: Disk

    var drives: [DiskActivitySnapshot] {
        var read: UInt64 = 0
        var written: UInt64 = 0
        return times { time, busy, _ in
            read &+= UInt64(2 * 1_800_000 * (1 + max(busy, 0) * 20))
            written &+= UInt64(2 * 344_000 * (1 + max(busy, 0) * 30))
            let drive = BlockDriveCounters(
                id: 1, bytesRead: read, bytesWritten: written, location: .internal, bsdName: "disk0")
            return DiskActivitySnapshot(drives: [drive], timestamp: time)
        }
    }

    static let volumes: VolumesSnapshot = {
        let gigabyte: Int64 = 1_000_000_000
        func volume(_ name: String, _ kind: VolumeKind, total: Int64, free: Int64, drive: UInt64?) -> Volume {
            Volume(
                id: kind == .internal ? "/" : "/Volumes/\(name)", name: name, kind: kind,
                isStartup: kind == .internal, totalBytes: total * gigabyte, availableBytes: free * gigabyte,
                driveID: drive)
        }
        return VolumesSnapshot(
            volumes: [
                volume("Macintosh HD", .internal, total: 995, free: 382, drive: 1),
                volume("Backup", .external, total: 2_000, free: 140, drive: 2),
                volume("Studio NAS", .network, total: 8_000, free: 2_900, drive: nil),
            ],
            unmounted: [
                UnmountedVolume(id: "disk9s1", name: "Archive", sizeBytes: 500 * gigabyte, fileSystemKind: "exfat")
            ],
            timestamp: .now)
    }()

    // MARK: Network

    var network: [NetworkSnapshot] {
        // They start over at 4 GB, as macOS's do.
        var down: UInt32 = 0
        var up: UInt32 = 0
        return times { time, busy, _ in
            down &+= isOffline ? 0 : UInt32(2 * 8_400_000 * (1 + max(busy, 0) * 2))
            up &+= isOffline ? 0 : UInt32(2 * 1_200_000 * (1 + max(busy, 0)))
            let inUse = InterfaceRecord(
                name: "en0", isUp: true, isRunning: true, isLoopback: false, bytesIn: down, bytesOut: up,
                lastChange: 0, baudRate: nil, ipv4: isOffline ? [] : ["192.168.1.42"], ipv6: [])
            return NetworkSnapshot(
                interfaces: [inUse],
                ports: [HardwarePort(bsdName: "en0", displayName: "Wi-Fi", kind: .wifi)], primaryInterface: "en0",
                wifi: WiFiState(
                    interfaceName: "en0", isPoweredOn: true, ssid: "Home Wi-Fi", rssi: -52, transmitRateMbps: 866,
                    channel: 44, band: .ghz5),
                timestamp: time)
        }
    }

    static let configuration: NetworkConfiguration = {
        let wifi = ServiceAddressState(
            serviceID: "wifi", interfaceName: "en0", ipv4: ["192.168.1.42"], ipv6: [], ipv4Router: "192.168.1.1")
        return NetworkConfiguration(
            primaryInterface: "en0", primaryService: "wifi", ipv4Router: "192.168.1.1", ipv6Router: nil,
            dnsServers: ["192.168.1.1"], services: [wifi])
    }()

    static let traffic = [
        ProcessTraffic(pid: 1, name: "Safari", download: 6_900_000, upload: 310_000),
        ProcessTraffic(pid: 2, name: "Photos", download: 1_120_000, upload: 840_000),
        ProcessTraffic(pid: 3, name: "Mail", download: 380_000, upload: 50_000),
        ProcessTraffic(pid: 4, name: "Music", download: 90_000, upload: 0),
    ]

    // MARK: Battery

    var battery: [BatterySnapshot] {
        times { _, _, index in
            BatterySnapshot(
                charge: isStrained ? 0.12 : 0.8 - Double(count - 1 - index) / 2_000,
                state: isStrained ? .discharging : .charging, isOnACPower: !isStrained,
                minutesRemaining: isStrained ? 21 : 38, condition: .normal, maximumCapacity: 0.91, cycleCount: 175,
                adapter: isStrained ? nil : PowerAdapterDetails(watts: 140, name: "140W USB-C Power Adapter"),
                batteryWatts: 24.6, temperatureCelsius: 31.2, systemWatts: 29.5)
        }
    }

    static let energy: [EnergySnapshot] = {
        let start = ContinuousClock.now
        return [0.0, 10].map { seconds in
            return EnergySnapshot(
                processes: zip(apps, [9.41, 2.26, 0.84, 0.31]).enumerated().map {
                    ProcessEnergy(
                        pid: Int32($0.offset + 1), startedAt: 1, name: $0.element.0,
                        nanojoules: UInt64($0.element.1 * seconds * 1e9))
                }, owners: owners, timestamp: start + .seconds(seconds))
        }
    }()
}
