import CoreAudio
import GaugeCore
import Observation
import SystemKit

/// The outputs, the one in use and its volume and mute. Updated when Core Audio reports a
/// change rather than on a timer, so the volume keys and System Settings show up at once.
@MainActor
@Observable
final class SoundModel {
    private static let logger = Log.logger(category: "sound")
    private static let observerKey = "output"

    /// Devices that can play.
    private(set) var outputs: [AudioDevice] = []
    /// The output in use, nil with none.
    private(set) var current: AudioDevice?
    /// Its volume, 0...1; nil when it has no volume control (for example HDMI).
    private(set) var volume: Float?
    /// Whether it is muted.
    private(set) var isMuted = false
    /// Whether its volume can be changed here.
    private(set) var canSetVolume = false
    /// Whether it is headphones.
    private(set) var isCurrentHeadphones = false
    /// Whether the model has read the system at least once.
    private(set) var hasRead = false
    /// Whether the last reading failed, so nobody knows which outputs there are.
    private(set) var isUnreadable = false
    /// The output alert sounds play through.
    private(set) var soundEffectsDevice: AudioDevice?
    /// Whether the volume is the display's own, set over DDC because macOS can't set it.
    private(set) var usesDisplaySpeakers = false
    /// Display speaker volumes read or set, by output uid: DDC is slow to read.
    @ObservationIgnored private var displayVolumes: [String: Float?] = [:]

    /// Below this a volume counts as silent, so setting it also mutes, as the volume keys do.
    static let silentVolume: Float = 0.005

    /// Called with the outputs and the one in use after each read, for device priority.
    @ObservationIgnored var onDevicesRead: (@MainActor ([AudioDevice], String?) -> Void)?
    /// Called once the user has switched outputs here, after the read that follows it.
    @ObservationIgnored var onOutputPicked: (@MainActor () -> Void)?
    /// Called when headphones are disconnected (see ``SoundRules/headphonesDisconnected``).
    @ObservationIgnored var onHeadphonesDisconnected: (@MainActor () -> Void)?

    /// Whether it only reads, for a look in Settings: no volume is lowered or put back.
    @ObservationIgnored var isReadOnly = false {
        didSet { if oldValue, !isReadOnly { lastOutputState = nil } }
    }

    @ObservationIgnored private let hardware: any SoundHardware
    @ObservationIgnored private var observedOutput: AudioObjectID?
    @ObservationIgnored private var isObserving = false
    /// The output at the last reading; nil at first, and again when nobody has read for a while. What was
    /// unplugged meanwhile went long ago.
    @ObservationIgnored private var lastOutputState: SoundOutputState?
    /// What lowering the volume for unplugged headphones changed, to put back when they return.
    @ObservationIgnored private(set) var lowered: LoweredSpeaker?

    init(hardware: any SoundHardware) {
        self.hardware = hardware
    }

    /// Reads the system and follows its changes until ``stop()``.
    func start() {
        isObserving = true
        observedOutput = nil
        lastOutputState = nil
        refresh()
    }

    /// Stops following changes.
    func stop() {
        isObserving = false
        observedOutput = nil
        hardware.stopObserving(key: Self.observerKey)
    }

    /// Reads everything again, and listens to the current output if it changed.
    func refresh() {
        let outputs = hardware.devices(.output)
        isUnreadable = hardware.lastListFailed
        let defaultID = hardware.defaultDevice(.output)
        let current = defaultID.flatMap { id in outputs.first { $0.id == id } }
        self.outputs = outputs
        self.current = current
        volume = current.flatMap { hardware.volume($0.id, scope: .output) }
        isMuted = current.flatMap { hardware.isMuted($0.id, scope: .output) } ?? false
        canSetVolume = current.map { hardware.canSetVolume($0.id, scope: .output) } ?? false
        isCurrentHeadphones = current.map(hardware.isHeadphones) ?? false
        usesDisplaySpeakers = false
        if let current, !canSetVolume, SoundRules.isDisplay(current) {
            let known = displayVolumes[current.uid] ?? hardware.displayVolume(current)
            displayVolumes[current.uid] = known
            if let known {
                usesDisplaySpeakers = true
                canSetVolume = true
                volume = known
            }
        }
        soundEffectsDevice = hardware.soundEffectsDevice().flatMap { id in outputs.first { $0.id == id } }
        hasRead = true
        // A list that can't be read says nothing about what was plugged in or out.
        if !isUnreadable {
            if !isReadOnly { noteOutput(current) }
            onDevicesRead?(outputs, current?.uid)
        }
        if isObserving, defaultID != observedOutput {
            observedOutput = defaultID
            hardware.observe(key: Self.observerKey, device: defaultID, scope: .output) { [weak self] in
                self?.refresh()
            }
        }
    }

    private func noteOutput(_ current: AudioDevice?) {
        let state = current.map { SoundOutputState(uid: $0.uid, isHeadphones: isCurrentHeadphones) }
        let disconnected = SoundRules.headphonesDisconnected(
            previous: lastOutputState, current: state, connectedUIDs: Set(outputs.map(\.uid)))
        let reconnected = state?.isHeadphones == true && lastOutputState?.isHeadphones != true
        lastOutputState = state
        if disconnected { onHeadphonesDisconnected?() }
        if reconnected { restoreLoweredSpeaker() }
    }

    // MARK: - Changes

    /// Plays through `device` from now on, as the user asked.
    func select(_ device: AudioDevice) {
        // not a text: for the log.
        let isDone = perform("switch output") { try hardware.setDefaultDevice(device.id, scope: .output) }
        if isDone { onOutputPicked?() }
    }

    /// Plays alert sounds and sound effects through `device`.
    func selectSoundEffects(_ device: AudioDevice) {
        // not a text: for the log.
        perform("switch sound effects output") { try hardware.setSoundEffectsDevice(device.id) }
    }

    /// Switches to the next output in the list, wrapping round; with a `cycle` of uids, only
    /// among those.
    func selectNextOutput(cycle: [String] = []) {
        guard let next = SoundRules.nextOutput(after: current?.uid, in: outputs, cycle: cycle) else { return }
        select(next)
    }

    /// Sets the current output's volume. As with the volume keys, a silent level also mutes it
    /// and any other level unmutes it.
    func setVolume(_ volume: Float) {
        guard let current, canSetVolume else { return }
        if usesDisplaySpeakers {
            if hardware.setDisplayVolume(volume, current) { displayVolumes[current.uid] = volume }
            refresh()
            return
        }
        perform("set volume") {  // not a text: for the log.
            try hardware.setVolume(volume, current.id, scope: .output)
            let silent = volume < Self.silentVolume
            if silent != isMuted, hardware.canMute(current.id, scope: .output) {
                try hardware.setMuted(silent, current.id, scope: .output)
            }
        }
    }

    /// Lowers the current output to `level` if it is louder, for headphones just unplugged, and
    /// remembers what it changed. At 0% it mutes too, as some speakers still whisper at 0.
    func lowerVolume(to level: Float) {
        guard let current, let volume, volume > level || (level == 0 && !isMuted) else { return }
        let mutes = level == 0 && !isMuted && hardware.canMute(current.id, scope: .output)
        perform("lower volume") {  // not a text: for the log.
            try hardware.setVolume(level, current.id, scope: .output)
            if mutes { try hardware.setMuted(true, current.id, scope: .output) }
        }
        lowered = LoweredSpeaker(uid: current.uid, previous: volume, setTo: level, didMute: mutes)
    }

    /// Headphones are back: the speaker gets its volume back, unless it was changed since, and
    /// is unmuted if lowering muted it. Kept for later if the speaker isn't connected now.
    private func restoreLoweredSpeaker() {
        guard let lowered, let speaker = outputs.first(where: { $0.uid == lowered.uid }) else { return }
        self.lowered = nil
        let now = hardware.volume(speaker.id, scope: .output)
        perform("restore volume") {  // not a text: for the log.
            if let now, abs(now - lowered.setTo) < Self.silentVolume {
                try hardware.setVolume(lowered.previous, speaker.id, scope: .output)
            }
            if lowered.didMute, hardware.isMuted(speaker.id, scope: .output) == true {
                try hardware.setMuted(false, speaker.id, scope: .output)
            }
        }
    }

    /// Mutes or unmutes the current output.
    func toggleMute() {
        guard let current, hardware.canMute(current.id, scope: .output) else { return }
        perform("mute") { try hardware.setMuted(!isMuted, current.id, scope: .output) }
    }

    /// Whether the current output can be muted.
    var canMute: Bool { current.map { hardware.canMute($0.id, scope: .output) } ?? false }

    /// Makes a change and reads everything again; returns whether it worked.
    @discardableResult
    private func perform(_ action: String, _ change: () throws -> Void) -> Bool {
        defer { refresh() }
        do {
            try change()
            return true
        } catch {
            Self.logger.error("Couldn't \(action, privacy: .public): \(String(describing: error), privacy: .public)")
            return false
        }
    }
}

/// A speaker turned down because headphones were unplugged.
struct LoweredSpeaker: Equatable {
    /// The speaker's uid.
    let uid: String
    /// Its volume before.
    let previous: Float
    /// The volume it was set to; a different one now means the user changed it.
    let setTo: Float
    /// Whether lowering muted it.
    let didMute: Bool
}
