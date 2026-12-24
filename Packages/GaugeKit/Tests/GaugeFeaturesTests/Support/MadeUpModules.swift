import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SystemKit

@testable import BatteryFeature
@testable import BluetoothFeature
@testable import CPUFeature
@testable import ClockFeature
@testable import DiskFeature
@testable import GPUFeature
@testable import KeepAwakeFeature
@testable import MemoryFeature
@testable import NetworkFeature
@testable import SensorsFeature
@testable import SoundFeature

/// The app's modules on a made-up Mac with the readings of the design's boards, for pictures and tests of
/// what they show together.
///
/// They are the real ones: only what they read is made up, so a picture can't show something the app
/// doesn't draw.
@MainActor
struct MadeUpModules {
    enum Mac: String, CaseIterable {
        /// All is well.
        case fine
        /// Memory is short, it is hot and the battery is low.
        case strained
        /// No network adapter is connected.
        case offline
        /// Nothing was read yet.
        case starting
        /// Every read fails.
        case unreadable
    }

    let all: [any Feature]
    /// Their settings, in memory: nothing of the user's is read or written.
    let settings: SettingsStore

    subscript(_ id: FeatureID) -> any Feature {
        guard let feature = all.first(where: { $0.featureID == id }) else { preconditionFailure("No \(id)") }
        return feature
    }

    /// The modules after `samples` readings; 300 fill their graphs. The last one is repeated from then on,
    /// or `spare` more follow, for modules that go on reading.
    init(_ mac: Mac, samples: Int = 2, spare: Int = 0) async {
        let maker = Maker(mac, samples: samples + spare)
        settings = maker.settings
        let cpu = maker.cpu
        let gpu = maker.gpu
        let memory = maker.memory
        let sensors = maker.sensors
        let network = maker.network
        let disk = maker.disk
        let battery = maker.battery
        let bluetooth = maker.bluetooth
        let sound = maker.sound
        all = [cpu, gpu, memory, sensors, network, disk, battery, bluetooth, sound, maker.keepAwake, maker.clock]
        guard mac != .starting else { return }

        for _ in 0..<max(samples, 3) {
            await cpu.model.sample()
            await gpu.model.sample()
            await memory.model.sample()
            await sensors.model.sample()
            await network.model.sample()
            // Looked at while it reads, so that the list is measured, as when its block is open.
            disk.model.isDetailOpen = true
            await disk.model.sample()
            disk.model.isDetailOpen = false
            await battery.model.sample()
        }
        battery.energy.open()
        for _ in 0..<4 { await battery.energy.sample() }
        await bluetooth.devices.refresh(forceReport: true)
        sound.start(sampler: Sampler())
        network.localNetwork.start()
        network.processes.open()
        _ = await waitUntil(timeout: .seconds(20)) {
            network.localNetwork.configuration != nil && (network.processes.processes != nil || mac == .unreadable)
        }
        network.processes.close()
    }
}

/// Makes the modules, each on its made-up reader and with settings in memory.
@MainActor
private struct Maker {
    let settings: SettingsStore
    private let mac: MadeUpModules.Mac
    private let defaults = TestDefaults().defaults
    private let readings: MadeUpReadings

    init(_ mac: MadeUpModules.Mac, samples: Int) {
        self.mac = mac
        defaults.set(["Europe/London", "Asia/Tokyo"], forKey: "clock.cities")
        settings = SettingsStore(defaults: defaults)
        readings = MadeUpReadings(isStrained: mac == .strained, isOffline: mac == .offline, count: samples)
    }

    /// `values`, or none on a Mac that can't be read.
    private func script<Value>(_ values: [Value]) -> ReadScript<Value> {
        ReadScript(values: mac == .unreadable ? [] : values)
    }

    var cpu: CPUMonitor {
        let cpu = CPUMonitor(
            reader: MadeUpCPU(readings: script(readings.cpu)), topology: MadeUpReadings.topology,
            preferences: CPUPreferences(defaults: defaults), settings: settings)
        cpu.model.includeProcesses = true
        return cpu
    }

    /// The GPU was there when the app started, or the Mac would have no module for it.
    var gpu: GPUMonitor {
        let later = mac == .unreadable ? [nil] : readings.gpu
        return GPUMonitor(
            reader: MadeUpGPU(readings: ReadScript(values: [readings.gpu[0]] + later)), settings: settings,
            retryDelays: [])
    }

    var memory: MemoryMonitor {
        let memory = MemoryMonitor(
            reader: MadeUpMemory(readings: script(readings.memory)),
            preferences: MemoryPreferences(defaults: defaults), settings: settings)
        memory.model.includeProcesses = true
        return memory
    }

    var sensors: SensorsMonitor {
        SensorsMonitor(
            reader: MadeUpSensors(readings: script(readings.sensors)),
            preferences: SensorsPreferences(defaults: defaults), temperatureUnit: { .celsius }, settings: settings)
    }

    var network: NetworkMonitor {
        NetworkMonitor(
            reader: MadeUpTraffic(readings: script(readings.network)),
            preferences: NetworkPreferences(defaults: defaults), locationAccess: GivenLocation(),
            publicAddress: NoPublicAddress(),
            changeWatcher: QuietNetwork(),
            configurationReader: MadeUpConfiguration(value: MadeUpReadings.configuration),
            processReader: MadeUpNetworkProcesses(readings: script([MadeUpReadings.traffic])), settings: settings)
    }

    var disk: DiskMonitor {
        DiskMonitor(
            reader: MadeUpDisks(activity: script(readings.drives), volumes: script([MadeUpReadings.volumes])),
            volumeActions: UntouchedDisks(), notificationCenter: NotificationCenter(), settings: settings,
            preferences: DiskPreferences(defaults: defaults))
    }

    var battery: BatteryMonitor {
        BatteryMonitor(
            reader: MadeUpBattery(readings: script(readings.battery)),
            energyReader: MadeUpEnergy(readings: script(MadeUpReadings.energy)), settings: settings,
            preferences: BatteryPreferences(defaults: defaults))
    }

    var bluetooth: BluetoothMonitor {
        BluetoothMonitor(
            reader: MadeUpDevices(hasDevices: mac != .unreadable), settings: settings,
            preferences: BluetoothPreferences(defaults: defaults))
    }

    var sound: SoundMonitor {
        SoundMonitor(
            hardware: MadeUpAudio(isReadable: mac != .unreadable), preferences: SoundPreferences(defaults: defaults),
            settings: settings, defaults: defaults)
    }

    var keepAwake: KeepAwakeMonitor {
        let still = StillMac()
        let keepAwake = KeepAwakeMonitor(
            preferences: KeepAwakePreferences(defaults: defaults), sleep: still, power: still, clock: still,
            notificationCenter: NotificationCenter())
        keepAwake.start(sampler: Sampler())
        if mac == .strained { keepAwake.model.turnOn(.oneHour) }
        return keepAwake
    }

    var clock: ClockMonitor {
        let place = ClockPlace(
            timeZone: TimeZone(identifier: "Asia/Kolkata") ?? .gmt,
            calendar: ViewRenderer.writes ? .current : Calendar(identifier: .gregorian),
            // Pictures are drawn in a language: the dates read as they would on a Mac set to it.
            locale: ViewRenderer.writes ? .current : Locale(identifier: "en_GB"))
        let clock = ClockMonitor(
            preferences: ClockPreferences(defaults: defaults), ticker: ClockTicker(), place: place, settings: settings)
        clock.model.tickedAt = StillMac.date
        return clock
    }
}
