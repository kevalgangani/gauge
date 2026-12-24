import CoreAudio
import Foundation
import GaugeCore
import GaugeUI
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
@testable import SoundFeature
@testable import SwitcherFeature

/// Writes down everything Gauge would change on the Mac: a volume, a microphone, sleep, a disk, a
/// shortcut of macOS's. Reading isn't written down.
final class MacChanges: Sendable {
    private let log = OSAllocatedUnfairLock(initialState: [String]())

    /// What was asked for so far, in order.
    var all: [String] { log.withLock { $0 } }

    func add(_ change: String) { log.withLock { $0.append(change) } }
}

private struct NothingToRead: Error {}

// MARK: - Readers

struct StandInCPU: CPUReading {
    func read(includeProcesses: Bool) throws -> CPUSnapshot { throw NothingToRead() }
}

struct StandInGPU: GPUReading {
    func read() -> GPUStatistics? {
        GPUStatistics(
            deviceUtilization: 0.2, rendererUtilization: 0.2, tilerUtilization: 0.1, model: "Test", coreCount: 8)
    }
}

struct StandInMemory: MemoryReading {
    func read(includeProcesses: Bool) throws -> MemorySnapshot { throw NothingToRead() }
}

struct StandInSensors: SensorReading {
    func inventory() -> SensorInventory { SensorInventory(hasTemperatures: true, fanCount: 2) }
    func read(includeAll: Bool) throws -> SensorSnapshot { throw NothingToRead() }
}

struct StandInBattery: BatteryReading {
    func hasBattery() -> Bool { true }
    func read() throws -> BatterySnapshot { throw NothingToRead() }
}

struct StandInEnergy: EnergyReading {
    func read() throws -> EnergySnapshot { throw NothingToRead() }
}

struct StandInMouse: DeviceBatteryReading {
    func hidBatteries() -> [HIDAccessoryBattery] {
        [HIDAccessoryBattery(address: "aa-bb-cc-dd-ee-ff", product: "Magic Mouse", percent: 50)]
    }
    func report() async -> Data? { nil }
}

/// A startup disk and an external one, the one that `settings-1.7.0.json` has in the menu bar.
struct StandInDisks: DiskReading {
    func readActivity() throws -> DiskActivitySnapshot { throw NothingToRead() }
    func readStartupVolume() throws -> VolumesSnapshot { throw NothingToRead() }
    func readVolumes(measuring uuids: Set<String>?) throws -> VolumesSnapshot {
        func volume(_ id: String, _ name: String, _ kind: VolumeKind, _ uuid: String) -> Volume {
            Volume(
                id: id, name: name, kind: kind, isStartup: id == "/", totalBytes: 1000, availableBytes: 250,
                uuid: uuid, isRemovable: false, purgeableBytes: 0, driveID: nil)
        }
        return VolumesSnapshot(
            volumes: [
                volume("/", "Macintosh HD", .internal, "MAIN"),
                volume("/Volumes/Backup", "Backup", .external, "1A2B3C4D"),
                volume("/Volumes/Installer", "Installer", .diskImage, "5E6F7A8B"),
            ], timestamp: .now)
    }
}

struct StandInNetwork: NetworkReading, NetworkProcessReading, NetworkChangeWatching, NetworkConfigurationReading {
    func read(includeWiFi: Bool) throws -> NetworkSnapshot { throw NothingToRead() }
    func read() async throws -> [ProcessTraffic] { [] }
    func start(
        onConfigurationChange: @escaping @Sendable () -> Void, onReachabilityChange: @escaping @Sendable (Bool) -> Void
    ) -> Bool { true }
    func stop() {}
    func configuration() -> NetworkConfiguration {
        NetworkConfiguration(
            primaryInterface: nil, primaryService: nil, ipv4Router: nil, ipv6Router: nil, dnsServers: [], services: [])
    }
    func wifiName() -> String? { nil }
}

// MARK: - What can change the Mac

@MainActor final class StandInLocation: LocationAccess {
    let changes: MacChanges
    let isAuthorized = false
    let isDenied = false

    init(_ changes: MacChanges) { self.changes = changes }

    func requestAccess() { changes.add("asks for the location") }
}

/// In place of the service on the internet. Asking it is fine while the option is on.
struct StandInPublicAddress: PublicAddressProviding {
    let changes: MacChanges
    let isWanted: @MainActor @Sendable () -> Bool

    func lookUp(_ family: IPFamily) async throws -> PublicAddressInfo {
        if await !isWanted() { changes.add("asks for the public address") }
        throw NothingToRead()
    }
}

struct StandInVolumes: VolumeActing {
    let changes: MacChanges
    func unmount(mountPoint: String, ejectingDisk: Bool) async throws(VolumeActionError) {
        changes.add("ejects \(mountPoint)")
    }
    func mount(bsdName: String) async throws(VolumeActionError) { changes.add("mounts \(bsdName)") }
}

@MainActor final class StandInWakefulness: SleepPreventing, KeepAwakePower, KeepAwakeClock {
    private struct Held: SleepPrevention, KeepAwakeTask {
        func release() {}
        func cancel() {}
    }

    let changes: MacChanges
    init(_ changes: MacChanges) { self.changes = changes }

    func prevent(_ kind: PowerAssertionKind) throws -> any SleepPrevention {
        changes.add("keeps awake: \(kind)")
        return Held()
    }
    func battery() -> KeepAwakeBattery? { KeepAwakeBattery(percent: 80, isInUse: false) }
    func onChange(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask { Held() }
    var now: ContinuousClock.Instant { .now }
    var date: Date { .now }
    func schedule(at instant: ContinuousClock.Instant, _ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask {
        Held()
    }
    func onWake(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask { Held() }
}

/// Speakers and headphones, two microphones, and Music playing. The preferred microphone and the
/// settings of Music are those of `settings-1.7.0.json`.
@MainActor final class StandInAudio: SoundHardware, AppAudioSystem {
    private final class Route: AppAudioRoute {
        let processObjectIDs: [AudioObjectID] = []
        let outputUID = ""
        let renderedFrames: UInt64 = 0
        func setGain(_ gain: Float) {}
        func stop() {}
    }

    private static let devices = [
        AudioDevice(
            id: 1, uid: "BuiltInSpeakerDevice", name: "Speakers", transport: .builtIn, hasOutput: true,
            hasInput: false),
        AudioDevice(
            id: 2, uid: "Headphones", name: "Headphones", transport: .bluetooth, hasOutput: true, hasInput: false),
        AudioDevice(
            id: 3, uid: "BuiltInMicrophoneDevice", name: "Microphone", transport: .builtIn, hasOutput: false,
            hasInput: true),
        AudioDevice(id: 4, uid: "USB", name: "USB Microphone", transport: .usb, hasOutput: false, hasInput: true),
    ]

    let changes: MacChanges
    private var defaultDevices: [AudioScope: AudioObjectID] = [.output: 1, .input: 4]
    private var volumes: [AudioObjectID: Float] = [:]
    private var muted: Set<AudioObjectID> = []
    private var effectsDevice: AudioObjectID = 1

    init(_ changes: MacChanges) { self.changes = changes }

    let lastListFailed = false
    func devices(_ scope: AudioScope) -> [AudioDevice] {
        Self.devices.filter { scope == .output ? $0.hasOutput : $0.hasInput }
    }
    func defaultDevice(_ scope: AudioScope) -> AudioObjectID? { defaultDevices[scope] }
    func setDefaultDevice(_ id: AudioObjectID, scope: AudioScope) throws {
        defaultDevices[scope] = id
        changes.add("switches \(scope) to \(id)")
    }
    func volume(_ id: AudioObjectID, scope: AudioScope) -> Float? { volumes[id] ?? 0.5 }
    func setVolume(_ volume: Float, _ id: AudioObjectID, scope: AudioScope) throws {
        volumes[id] = volume
        changes.add("sets the volume of \(id) to \(volume)")
    }
    func isMuted(_ id: AudioObjectID, scope: AudioScope) -> Bool? { muted.contains(id) }
    func setMuted(_ muted: Bool, _ id: AudioObjectID, scope: AudioScope) throws {
        if muted { self.muted.insert(id) } else { self.muted.remove(id) }
        changes.add("sets mute of \(id) to \(muted)")
    }
    func canSetVolume(_ id: AudioObjectID, scope: AudioScope) -> Bool { true }
    func canMute(_ id: AudioObjectID, scope: AudioScope) -> Bool { true }
    func isHeadphones(_ device: AudioDevice) -> Bool { device.id == 2 }
    func soundEffectsDevice() -> AudioObjectID? { effectsDevice }
    func setSoundEffectsDevice(_ id: AudioObjectID) throws {
        effectsDevice = id
        changes.add("switches sound effects to \(id)")
    }
    func recordingDevices() -> Set<AudioObjectID> { [] }
    func displayVolume(_ device: AudioDevice) -> Float? { nil }
    func setDisplayVolume(_ volume: Float, _ device: AudioDevice) -> Bool {
        changes.add("sets the volume of a display")
        return true
    }
    func observe(key: String, device: AudioObjectID?, scope: AudioScope, onChange: @escaping @MainActor () -> Void) {}
    func stopObserving(key: String) {}

    let isSupported = true
    private static let music = AudioProcess(
        objectID: 9, pid: 9, bundleID: "com.apple.music", isPlaying: true, outputDeviceIDs: [1])
    func processes() -> [AudioProcess] { [Self.music] }
    func identity(of process: AudioProcess) -> AppIdentity? {
        AppIdentity(id: "com.apple.music", name: "Music", bundleURL: nil)
    }
    func route(
        processObjectIDs: [AudioObjectID], appDevices: [AudioObjectID], outputUID: String, gain: Float,
        onConfigurationChange: @escaping @MainActor () -> Void
    ) throws -> any AppAudioRoute {
        changes.add("routes an app's sound at \(gain)")
        return Route()
    }
    func listen(_ handler: @escaping @MainActor () -> Void) {}
    func stopListening() {}
}

/// macOS's own shortcuts, all on, and the watching of keys.
final class StandInKeys: SystemShortcuts, KeyWatching {
    let changes: MacChanges
    init(_ changes: MacChanges) { self.changes = changes }

    func isEnabled(_ id: Int32) -> Bool? { true }
    func keys(of id: Int32) -> (keyCode: UInt16, modifiers: UInt32)? { nil }
    func setEnabled(_ id: Int32, _ isEnabled: Bool) -> Bool {
        changes.add("turns macOS's shortcut \(id) \(isEnabled ? "on" : "off")")
        return true
    }

    func start() -> Bool {
        changes.add("watches the keys")
        return true
    }
    func stop() {}
    func setWatching(_ isWatching: Bool) -> Bool { true }
    func revive() -> Bool { true }
    func use(_ table: ShortcutTable) {}
    func setRecording(_ isRecording: Bool) {}
    func close(session: Int) {}
}
