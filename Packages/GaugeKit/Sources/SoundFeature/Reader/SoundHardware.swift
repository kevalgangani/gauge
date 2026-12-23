import CoreAudio
import GaugeCore
import SystemKit

/// The audio system as the Sound module sees it: devices, the defaults, volume and mute on
/// either side, and change notifications. ``SystemSoundHardware`` is the real one; tests use
/// a fake.
@MainActor
protocol SoundHardware: AnyObject {
    /// Devices that can play (`.output`) or record (`.input`), in the system's order; empty
    /// when the list can't be read (see ``lastListFailed``).
    func devices(_ scope: AudioScope) -> [AudioDevice]
    /// Whether the last ``devices(_:)`` couldn't read the list, so an empty answer means
    /// "unknown", not "none".
    var lastListFailed: Bool { get }
    /// The default device's id for `scope`, or nil when there is none.
    func defaultDevice(_ scope: AudioScope) -> AudioObjectID?
    /// Makes `id` the default device for `scope`.
    func setDefaultDevice(_ id: AudioObjectID, scope: AudioScope) throws
    /// The volume of `id` for `scope`, 0...1; nil without a volume control.
    func volume(_ id: AudioObjectID, scope: AudioScope) -> Float?
    /// Sets the volume of `id` for `scope`.
    func setVolume(_ volume: Float, _ id: AudioObjectID, scope: AudioScope) throws
    /// Whether `id` is muted for `scope`; nil without a mute control.
    func isMuted(_ id: AudioObjectID, scope: AudioScope) -> Bool?
    /// Mutes or unmutes `id` for `scope`.
    func setMuted(_ muted: Bool, _ id: AudioObjectID, scope: AudioScope) throws
    /// Whether the volume of `id` for `scope` can be changed.
    func canSetVolume(_ id: AudioObjectID, scope: AudioScope) -> Bool
    /// Whether `id` can be muted for `scope`.
    func canMute(_ id: AudioObjectID, scope: AudioScope) -> Bool
    /// Whether output `device` is headphones now.
    func isHeadphones(_ device: AudioDevice) -> Bool
    /// The output alert sounds play through, or nil when there is none.
    func soundEffectsDevice() -> AudioObjectID?
    /// Plays alert sounds through `id`.
    func setSoundEffectsDevice(_ id: AudioObjectID) throws
    /// The inputs another app is recording from now.
    func recordingDevices() -> Set<AudioObjectID>
    /// The volume of a display's own speakers, set over DDC, for display output `device`; nil
    /// when there are none that answer.
    func displayVolume(_ device: AudioDevice) -> Float?
    /// Sets a display's speaker volume over DDC; false if it didn't take it.
    func setDisplayVolume(_ volume: Float, _ device: AudioDevice) -> Bool
    /// Calls `onChange` when the device list or a default changes, or the volume, mute or
    /// data source of `device` in `scope` does, until `stopObserving(key:)` with the same key.
    /// A second call with a key replaces the first.
    func observe(key: String, device: AudioObjectID?, scope: AudioScope, onChange: @escaping @MainActor () -> Void)
    /// Stops the notifications registered under `key`.
    func stopObserving(key: String)
}

/// The Core Audio HAL, through ``AudioHardware``.
@MainActor
final class SystemSoundHardware: SoundHardware {
    private static let logger = Log.logger(category: "sound")
    private var tokens: [String: [AudioListenerToken]] = [:]
    private var displays: [String: DisplaySpeakers?] = [:]
    /// What to call when something changes, by observer key.
    private var handlers: [String: @MainActor () -> Void] = [:]
    /// Finding out what a Bluetooth output is counts as a change of it.
    private lazy var bluetoothKinds = BluetoothOutputKinds { [weak self] in
        for handler in (self?.handlers ?? [:]).values { handler() }
    }
    private(set) var lastListFailed = false

    func devices(_ scope: AudioScope) -> [AudioDevice] {
        do {
            defer { lastListFailed = false }
            return try AudioHardware.devices().filter { device in
                (scope == .output ? device.hasOutput : device.hasInput)
                    && AudioHardware.isSelectable(device, scope: scope)
            }
        } catch {
            Self.logger.error("Couldn't list audio devices: \(String(describing: error), privacy: .public)")
            lastListFailed = true
            return []
        }
    }

    func defaultDevice(_ scope: AudioScope) -> AudioObjectID? {
        guard let id = try? AudioHardware.defaultDevice(scope), id != kAudioObjectUnknown else { return nil }
        return id
    }

    func setDefaultDevice(_ id: AudioObjectID, scope: AudioScope) throws {
        try AudioHardware.setDefaultDevice(id, scope: scope)
    }

    func volume(_ id: AudioObjectID, scope: AudioScope) -> Float? { AudioHardware.volume(id, scope: scope) }

    func setVolume(_ volume: Float, _ id: AudioObjectID, scope: AudioScope) throws {
        try AudioHardware.setVolume(volume, id, scope: scope)
    }

    func isMuted(_ id: AudioObjectID, scope: AudioScope) -> Bool? { AudioHardware.isMuted(id, scope: scope) }

    func setMuted(_ muted: Bool, _ id: AudioObjectID, scope: AudioScope) throws {
        try AudioHardware.setMuted(muted, id, scope: scope)
    }

    func canSetVolume(_ id: AudioObjectID, scope: AudioScope) -> Bool {
        AudioHardware.canSetVolume(id, scope: scope)
    }

    func canMute(_ id: AudioObjectID, scope: AudioScope) -> Bool { AudioHardware.canMute(id, scope: scope) }

    func isHeadphones(_ device: AudioDevice) -> Bool {
        SoundRules.isHeadphones(
            name: device.name, uid: device.uid, dataSource: AudioHardware.dataSource(device.id, scope: .output),
            dataSourceName: AudioHardware.dataSourceName(device.id, scope: .output),
            terminalTypes: AudioHardware.outputTerminalTypes(of: device.id),
            bluetooth: device.transport == .bluetooth ? bluetoothKinds.kind(of: device) : .unknown)
    }

    func soundEffectsDevice() -> AudioObjectID? {
        guard let id = try? AudioHardware.soundEffectsDevice(), id != kAudioObjectUnknown else { return nil }
        return id
    }

    func setSoundEffectsDevice(_ id: AudioObjectID) throws {
        try AudioHardware.setSoundEffectsDevice(id)
    }

    func displayVolume(_ device: AudioDevice) -> Float? {
        speakers(for: device)?.volume()
    }

    func setDisplayVolume(_ volume: Float, _ device: AudioDevice) -> Bool {
        speakers(for: device)?.setVolume(volume) ?? false
    }

    private func speakers(for device: AudioDevice) -> DisplaySpeakers? {
        if let known = displays[device.uid] { return known }
        let found = DisplaySpeakers.speakers(named: device.name)
        displays[device.uid] = found
        return found
    }

    func recordingDevices() -> Set<AudioObjectID> {
        guard #available(macOS 14.2, *) else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        return Set(AudioProcesses.all().filter { $0.pid != own && $0.isRecording }.flatMap(\.inputDeviceIDs))
    }

    func observe(key: String, device: AudioObjectID?, scope: AudioScope, onChange: @escaping @MainActor () -> Void) {
        stopObserving(key: key)
        let handler: @Sendable () -> Void = { MainActor.assumeIsolated { onChange() } }
        var tokens = AudioHardware.listenForDevices(handler: handler)
        if let device {
            let propertyScope =
                scope == .output ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput
            tokens += [kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute, kAudioDevicePropertyDataSource]
                .map { AudioHardware.listen(device, $0, scope: propertyScope, handler: handler) }
            if scope == .input {
                // An app started or stopped recording: Mic Mute warns about an input it can't mute.
                tokens.append(
                    AudioHardware.listen(
                        device, kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal,
                        handler: handler))
            }
        }
        self.tokens[key] = tokens
        handlers[key] = onChange
    }

    func stopObserving(key: String) {
        for token in tokens[key] ?? [] { token.cancel() }
        tokens[key] = nil
        handlers[key] = nil
    }
}
