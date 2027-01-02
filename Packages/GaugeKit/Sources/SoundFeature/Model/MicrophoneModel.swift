import CoreAudio
import Foundation
import GaugeCore
import Observation
import SystemKit

/// What one input device was before Mic Mute, so turning it off puts it back exactly.
struct SavedInputState: Codable, Equatable, Sendable {
    /// The device's mute before; nil when it has no mute control.
    var wasMuted: Bool?
    /// The device's input level before; nil when it has no level control.
    var volume: Float?

    /// Whether it was silent already, by everything it has: there is nothing to put back.
    var isSilent: Bool { wasMuted != false && (volume ?? 0) == 0 }
}

/// Why Mic Mute shows a warning.
enum MicMuteWarning: Equatable, Sendable {
    /// These inputs couldn't be confirmed silent.
    case notMuted([String])
    /// These inputs couldn't be confirmed back as they were.
    case notRestored([String])
    /// The inputs couldn't be read, so none could be confirmed muted.
    case unreadable
}

/// The input devices, the one in use and its level, the preferred microphone, and Mic Mute
/// (in `MicrophoneModel+MicMute.swift`).
///
/// A preferred microphone is switched back to whenever it is connected and macOS moved to
/// another (AirPods often take over the input when they connect). With device priority on for
/// microphones, priority decides instead, and the preferred one waits.
@MainActor
@Observable
final class MicrophoneModel {
    static let logger = Log.logger(category: "sound")
    private static let observerKey = "input"
    private static let preferredKey = "sound.mic.preferred"

    /// Devices that can record.
    private(set) var inputs: [AudioDevice] = []
    /// The input in use, nil with none.
    private(set) var current: AudioDevice?
    /// Its level, 0...1; nil without a level control.
    private(set) var volume: Float?
    /// Whether its level can be changed here.
    private(set) var canSetVolume = false
    /// The microphone to keep using, by uid; nil to follow macOS.
    private(set) var preferredUID: String?
    /// Whether the input in use reads as silent: its level is 0, or it has none and says it is muted.
    private(set) var isCurrentSilent = false
    /// Whether every input read as silent when they were last looked at.
    var isEverythingSilent = false
    /// Whether the model has read the system at least once.
    private(set) var hasRead = false
    /// Whether the last reading failed, so nobody knows which inputs there are.
    private(set) var isUnreadable = false
    /// Whether Mic Mute is on.
    var isMicMuted = false
    /// What Mic Mute couldn't confirm, if anything.
    var warning: MicMuteWarning?
    /// Whether a call app unmuting its microphone turns Mic Mute off.
    var allowsCallAppsToUnmute: Bool {
        didSet { defaults.set(allowsCallAppsToUnmute, forKey: MicMuteKey.callApps) }
    }

    /// Called with the inputs and the one in use after each read, for device priority.
    @ObservationIgnored var onDevicesRead: (@MainActor ([AudioDevice], String?) -> Void)?
    /// Called once the user has switched microphones here, after the read that follows it.
    @ObservationIgnored var onInputPicked: (@MainActor () -> Void)?
    /// Whether device priority decides the microphone, so the preferred one waits.
    @ObservationIgnored var priorityDecides: @MainActor () -> Bool = { false }
    /// Called when Mic Mute turns on (true) or off, to show it on screen.
    @ObservationIgnored var onMicMuteChanged: (@MainActor (Bool) -> Void)?
    /// Whether the switch in the dropdown is what turns Mic Mute on or off at this moment.
    @ObservationIgnored private(set) var isSwitching = false

    /// Whether it only reads, for a look in Settings, until somebody turns Mic Mute on or off.
    @ObservationIgnored var isReadOnly = false

    @ObservationIgnored let hardware: any SoundHardware
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored private var observedInput: AudioObjectID?
    @ObservationIgnored private var isObserving = false
    /// What each input was before Mic Mute, by device uid, while it is on.
    @ObservationIgnored var saved: [String: SavedInputState]
    /// What still has to be put back on inputs unplugged while Mic Mute was on.
    @ObservationIgnored var owed: [String: SavedInputState]
    /// What the inputs were told last and don't do yet, by uid.
    @ObservationIgnored var writes: [String: InputWrite] = [:]
    /// The time in seconds, and what waits for a while; tests bring their own.
    @ObservationIgnored var clock: @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    @ObservationIgnored var after: DevicePriorityModel.Scheduler = DevicePriorityModel.afterInRealTime
    /// Inputs Mic Mute has confirmed silent, and whose mute switch, if any, is on, so a reopened one is a
    /// change, not a slow driver. By id: one that comes back has another, and hasn't been muted yet.
    @ObservationIgnored var confirmed: Set<AudioObjectID> = []
    /// How many mutes in a row each input read live straight after, by uid.
    @ObservationIgnored var refusals: [String: Int] = [:]
    /// The inputs watched while Mic Mute is on, by observer key.
    @ObservationIgnored var mutedObservers: Set<String> = []
    /// The inputs Mic Mute was last checked against, nil while it is off.
    @ObservationIgnored var checkedInputs: CheckedInputs?
    /// The waits before each retry of muting; tests shorten them.
    @ObservationIgnored var retryWaits = MicrophoneModel.muteRetries
    /// Bumped on each Mic Mute change, so retries of an earlier one stop.
    @ObservationIgnored var generation = 0

    init(hardware: any SoundHardware, defaults: UserDefaults = .standard) {
        self.hardware = hardware
        self.defaults = defaults
        saved = StoredJSON.dictionary(SavedInputState.self, forKey: MicMuteKey.saved, in: defaults)
        owed = StoredJSON.dictionary(SavedInputState.self, forKey: MicMuteKey.owed, in: defaults)
        isMicMuted =
            defaults.object(forKey: MicMuteKey.isOn) as? Bool ?? (defaults.data(forKey: MicMuteKey.saved) != nil)
        allowsCallAppsToUnmute = defaults.flag(forKey: MicMuteKey.callApps, default: false)
        preferredUID = defaults.string(forKey: Self.preferredKey)
    }

    /// Turns Mic Mute on or off for the switch in the dropdown.
    func switchMicMute() {
        isSwitching = true
        defer { isSwitching = false }
        toggleMicMute()
    }

    /// Reads the system and follows its changes until ``stop()``.
    func start() {
        isObserving = true
        observedInput = nil
        checkedInputs = nil
        refresh()
    }

    /// Stops following changes.
    func stop() {
        isObserving = false
        observedInput = nil
        hardware.stopObserving(key: Self.observerKey)
    }

    /// Reads everything again: keeps Mic Mute in force, puts back inputs owed a restore, and
    /// switches back to the preferred microphone once started. While ``isReadOnly`` it only reads.
    func refresh() {
        let inputs = hardware.devices(.input)
        isUnreadable = hardware.lastListFailed
        self.inputs = inputs
        if !isReadOnly {
            if isMicMuted { enforceMute(inputs) } else { settleAfterMute(inputs) }
            // Mic Mute's shortcut works while nothing of Sound runs, and changes nothing else then.
            if isObserving { applyPreferred(inputs) }
        }
        let defaultID = hardware.defaultDevice(.input)
        let current = defaultID.flatMap { id in inputs.first { $0.id == id } }
        self.current = current
        volume = current.flatMap { hardware.volume($0.id, scope: .input) }
        canSetVolume = current.map { hardware.canSetVolume($0.id, scope: .input) } ?? false
        isCurrentSilent = current.map(readsAsSilent) ?? false
        noteSilence()
        hasRead = true
        // A list that can't be read says nothing about what was plugged in or out.
        if !isUnreadable { onDevicesRead?(inputs, current?.uid) }
        if isObserving, defaultID != observedInput {
            observedInput = defaultID
            hardware.observe(key: Self.observerKey, device: defaultID, scope: .input) { [weak self] in
                self?.refresh()
            }
        }
        guard !isReadOnly else { return }
        observeInputsWhileMuted(inputs)
        verifyMuteIfInputsChanged(inputs)
    }

    // MARK: - Choosing

    /// Records from `device`, and keeps to it while it is connected; nil follows macOS again.
    /// With device priority deciding, it only switches.
    func select(_ device: AudioDevice?) {
        if !priorityDecides() {
            preferredUID = device?.uid
            defaults.set(preferredUID, forKey: Self.preferredKey)
        }
        guard let device else { return }
        // not a text: for the log.
        let isDone = perform("switch input") { try hardware.setDefaultDevice(device.id, scope: .input) }
        if isDone { onInputPicked?() }
    }

    /// Whether the preferred microphone is unplugged, so the default is used until it's back.
    var isPreferredMissing: Bool {
        guard let preferredUID, !priorityDecides(), !isUnreadable else { return false }
        return !inputs.contains { $0.uid == preferredUID }
    }

    /// The preferred microphone's name, if it is connected.
    var preferredName: String? { inputs.first { $0.uid == preferredUID }?.name }

    private func applyPreferred(_ inputs: [AudioDevice]) {
        guard !priorityDecides(), let preferredUID,
            let preferred = inputs.first(where: { $0.uid == preferredUID }),
            hardware.defaultDevice(.input) != preferred.id
        else { return }
        do {
            try hardware.setDefaultDevice(preferred.id, scope: .input)
        } catch {
            Self.logger.error(
                "Couldn't switch back to the preferred microphone: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Level

    /// Sets the current input's level; not while Mic Mute is on, which keeps it at 0.
    func setVolume(_ volume: Float) {
        guard let current, canSetVolume, !isMicMuted else { return }
        // It counts instead of the level from before Mic Mute, should that still be on its way back.
        writes[current.uid] = nil
        // not a text: for the log.
        perform("set input level") { try hardware.setVolume(volume, current.id, scope: .input) }
    }

    /// Makes a change and reads everything again; returns whether it worked.
    @discardableResult
    func perform(_ action: String, _ change: () throws -> Void) -> Bool {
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

/// Where Mic Mute keeps its state, so it survives a relaunch.
enum MicMuteKey {
    static let saved = "sound.micMute.saved"
    static let owed = "sound.micMute.owed"
    static let isOn = "sound.micMute.on"
    static let callApps = "sound.micMute.callAppsUnmute"
}
