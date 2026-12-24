import CoreAudio
import Foundation
import SystemKit

/// Mic Mute: silences every input, keeps them silent, and puts each back exactly as it was.
///
/// - **Muting.** Each input's mute switch goes on and its level to 0: on many Macs the switch
///   alone doesn't stop capture. What each was before is saved first, once, so another app
///   raising a level meanwhile doesn't change what comes back. An input the user had already
///   silenced is left alone, so turning Mic Mute off never opens it.
/// - **Checking.** Every input is read back. One that isn't silent (a slow or stubborn driver)
///   is named in a warning and tried again after 0.25, 1, 3 and 8 seconds. A level raised by
///   another app while Mic Mute is on is put back to 0, and new inputs are muted as they come.
///   An input that reads live straight after being muted, ``refusalLimit`` times in a row (a
///   virtual driver that ignores the controls), isn't muted again on each change it reports:
///   every write makes it report another change, so it would never settle. An input with no
///   controls at all is only warned about while something records from it or it is the default.
/// - **Restoring.** Each input gets its saved mute and level back, read back and retried after
///   0.25 and 1 second. An input unplugged meanwhile gets its levels back when it returns.
/// - **Relaunch.** Mic Mute stays on across a relaunch, with what it saved.
/// - **Call apps.** Optionally, a call app unmuting a microphone it is recording from (its own
///   mute button) turns Mic Mute off everywhere.
extension MicrophoneModel {
    /// The waits before each retry of muting.
    static let muteRetries: [TimeInterval] = [0.25, 1, 3, 8]
    /// The waits before each retry of restoring.
    static let restoreRetries: [TimeInterval] = [0.25, 1]
    /// The input level above which a microphone counts as opened again. Levels are often kept in
    /// 255 steps (a MacBook's microphone read 192/255), so this lets a driver round 0 up by as
    /// many as five. On that microphone it is half a decibel above the bottom of the range, too
    /// little to notice; an app that opens a microphone sets far more.
    static let reopenedLevel: Float = 0.02
    /// How many mutes in a row an input can read live straight after before it is left alone.
    static let refusalLimit = 3

    /// Turns Mic Mute on or off.
    func toggleMicMute() {
        isReadOnly = false
        if isMicMuted { unmute() } else { mute() }
        refresh()
    }

    private func mute() {
        generation += 1
        saved = [:]
        userSilenced = []
        confirmed = []
        refusals = [:]
        warning = nil
        isMicMuted = true
        checkedInputs = nil
        enforceMute(hardware.devices(.input))
        onMicMuteChanged?(true)
    }

    private func unmute() {
        generation += 1
        let present = Set(hardware.devices(.input).map(\.uid))
        for (uid, state) in saved where !present.contains(uid) { owed[uid] = state }
        let restoring = saved.filter { present.contains($0.key) }
        saved = [:]
        userSilenced = []
        confirmed = []
        refusals = [:]
        warning = nil
        isMicMuted = false
        save()
        restore(restoring, attempt: 0)
        onMicMuteChanged?(false)
    }

    /// Silences every input in `devices` it owns or newly takes, saving each one's state first.
    /// An input that keeps refusing is skipped unless `retrying` (a timed retry, which is bounded).
    func enforceMute(_ devices: [AudioDevice], retrying: Bool = false) {
        let recording = allowsCallAppsToUnmute ? hardware.recordingDevices() : []
        for device in devices where !userSilenced.contains(device.uid) {
            let controls = controls(device)
            if saved[device.uid] == nil {
                guard !isSilencedByUser(controls) else {
                    userSilenced.insert(device.uid)
                    continue
                }
                saved[device.uid] = SavedInputState(wasMuted: controls.muted, volume: controls.volume)
            }
            if confirmed.contains(device.uid), isReopened(controls), recording.contains(device.id) {
                // A call app's own unmute: hand the microphones back.
                toggleMicMute()
                return
            }
            if !retrying, refusals[device.uid, default: 0] >= Self.refusalLimit { continue }
            silence(device, controls)
        }
        save()
    }

    /// Checks Mic Mute from the start whenever the inputs change, or one with no controls comes
    /// into or out of use, so its warning is about the microphones there are now.
    func verifyMuteIfInputsChanged(_ devices: [AudioDevice]) {
        guard isMicMuted else {
            checkedInputs = nil
            return
        }
        noteSilence()
        let uncontrolled = devices.filter { !hasControls(controls($0)) }
        let inUse = uncontrolled.isEmpty ? [] : inputsInUse()
        let inputs = CheckedInputs(
            uids: Set(devices.map(\.uid)),
            uncontrolledInUse: Set(uncontrolled.filter { inUse.contains($0.id) }.map(\.uid)),
            open: Set(devices.filter { hasControls(controls($0)) && !readsAsSilent($0) }.map(\.uid)),
            isUnreadable: hardware.lastListFailed)
        guard inputs != checkedInputs else { return }
        checkedInputs = inputs
        generation += 1
        verifyMute(attempt: 0)
    }

    /// The inputs something records from, and the default one.
    private func inputsInUse() -> Set<AudioObjectID> {
        hardware.recordingDevices().union(hardware.defaultDevice(.input).map { [$0] } ?? [])
    }

    /// Reads every owned input back, and warns about those not silent while it tries them again.
    func verifyMute(attempt: Int) {
        noteSilence()
        let all = hardware.devices(.input)
        // An unreadable list proves nothing: it is retried, and warned about, like a loud input.
        let unreadable = hardware.lastListFailed
        let devices = all.filter { saved[$0.uid] != nil }
        let loud = loudInputs(devices)
        confirmed.formUnion(devices.filter { isSilent(controls($0)) }.map(\.uid))
        guard !loud.isEmpty || unreadable else {
            warning = nil
            return
        }
        // Said at once, not after the last try: who thinks they are muted speaks freely.
        warning = unreadable ? .unreadable : .notMuted(loud.map(\.name))
        guard attempt < retryWaits.count else { return }
        let generation = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + retryWaits[attempt]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isMicMuted, self.generation == generation else { return }
                self.enforceMute(self.hardware.devices(.input), retrying: true)
                self.verifyMute(attempt: attempt + 1)
            }
        }
    }

    /// The inputs in `devices` that aren't silent. One with no controls can't be silenced, but
    /// counts only while something records from it or it is the default input: an idle one,
    /// such as an iPhone's microphone over Continuity, hears nothing.
    private func loudInputs(_ devices: [AudioDevice]) -> [AudioDevice] {
        var inUse: Set<AudioObjectID>?
        return devices.filter { device in
            let controls = controls(device)
            if isSilent(controls) { return false }
            guard !hasControls(controls) else { return true }
            if inUse == nil { inUse = inputsInUse() }
            return inUse?.contains(device.id) == true
        }
    }

    /// Puts `states` back on the inputs; retries those that don't read back, then warns.
    private func restore(_ states: [String: SavedInputState], attempt: Int) {
        let devices = hardware.devices(.input)
        var failed: [String: SavedInputState] = [:]
        for (uid, state) in states {
            guard let device = devices.first(where: { $0.uid == uid }) else {
                owed[uid] = state
                continue
            }
            write(state, to: device)
            if !matches(state, controls(device)) { failed[uid] = state }
        }
        save()
        guard !failed.isEmpty else { return }
        guard attempt < Self.restoreRetries.count else {
            warning = .notRestored(devices.filter { failed[$0.uid] != nil }.map(\.name))
            return
        }
        let generation = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.restoreRetries[attempt]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isMicMuted, self.generation == generation else { return }
                self.restore(failed, attempt: attempt + 1)
            }
        }
    }

    /// Inputs unplugged while Mic Mute was on get their levels back when they return.
    func restoreOwed(_ devices: [AudioDevice]) {
        let returning = owed.filter { uid, _ in devices.contains { $0.uid == uid } }
        guard !returning.isEmpty else { return }
        for uid in returning.keys { owed[uid] = nil }
        restore(returning, attempt: 0)
    }

    /// While Mic Mute is on, every input is watched, so a level raised elsewhere is caught.
    func observeInputsWhileMuted(_ devices: [AudioDevice]) {
        guard isMicMuted else {
            for key in mutedObservers { hardware.stopObserving(key: key) }
            mutedObservers = []
            return
        }
        for device in devices {
            let key = "micMute.\(device.uid)"
            guard mutedObservers.insert(key).inserted else { continue }
            hardware.observe(key: key, device: device.id, scope: .input) { [weak self] in
                guard let self, self.isMicMuted else { return }
                let devices = self.hardware.devices(.input)
                self.enforceMute(devices)
                self.verifyMuteIfInputsChanged(devices)
            }
        }
    }

    // MARK: - Controls

    /// An input's mute and level as they read now; nil for a control it doesn't have.
    struct Controls {
        let muted: Bool?
        let volume: Float?
    }

    private func controls(_ device: AudioDevice) -> Controls {
        Controls(
            muted: hardware.canMute(device.id, scope: .input) ? hardware.isMuted(device.id, scope: .input) : nil,
            volume: hardware.canSetVolume(device.id, scope: .input) ? hardware.volume(device.id, scope: .input) : nil)
    }

    private func hasControls(_ controls: Controls) -> Bool { controls.muted != nil || controls.volume != nil }

    /// Silent: its level reads 0, or, with no level control, its mute is on.
    private func isSilent(_ controls: Controls) -> Bool {
        if let volume = controls.volume { return volume == 0 }
        return controls.muted == true
    }

    /// Whether `device` reads as silent at this moment.
    func readsAsSilent(_ device: AudioDevice) -> Bool { isSilent(controls(device)) }

    /// Keeps ``isEverythingSilent`` true to the inputs, for what follows it, such as the menu bar.
    func noteSilence() {
        let isSilent = areAllSilent
        if isEverythingSilent != isSilent { isEverythingSilent = isSilent }
    }

    /// Whether every input reads as silent at this moment. One with no controls never does.
    var areAllSilent: Bool {
        let devices = hardware.devices(.input)
        return !hardware.lastListFailed && !devices.isEmpty && devices.allSatisfy(readsAsSilent)
    }

    private func isSilencedByUser(_ controls: Controls) -> Bool {
        guard hasControls(controls) else { return false }
        return controls.muted != false && (controls.volume ?? 0) == 0
    }

    private func isReopened(_ controls: Controls) -> Bool {
        controls.muted == false || (controls.volume ?? 0) > Self.reopenedLevel
    }

    private func silence(_ device: AudioDevice, _ controls: Controls) {
        let writesMute = controls.muted == false
        let writesVolume = controls.volume.map { $0 != 0 } ?? false
        guard writesMute || writesVolume else {
            if isSilent(controls) { refusals[device.uid] = nil }
            return
        }
        do {
            if writesMute { try hardware.setMuted(true, device.id, scope: .input) }
            if writesVolume { try hardware.setVolume(0, device.id, scope: .input) }
        } catch {
            Self.logger.error("Couldn't mute an input: \(String(describing: error), privacy: .public)")
        }
        guard !isSilent(self.controls(device)) else {
            refusals[device.uid] = nil
            return
        }
        refusals[device.uid, default: 0] += 1
        if refusals[device.uid] == Self.refusalLimit {
            Self.logger.notice("An input keeps reading live after muting; it is no longer muted on each change")
        }
    }

    private func write(_ state: SavedInputState, to device: AudioDevice) {
        do {
            if let volume = state.volume { try hardware.setVolume(volume, device.id, scope: .input) }
            if let wasMuted = state.wasMuted { try hardware.setMuted(wasMuted, device.id, scope: .input) }
        } catch {
            Self.logger.error("Couldn't restore an input: \(String(describing: error), privacy: .public)")
        }
    }

    private func matches(_ state: SavedInputState, _ controls: Controls) -> Bool {
        let volumeMatches = state.volume.map { abs(($0) - (controls.volume ?? -1)) < 0.005 } ?? true
        let muteMatches = state.wasMuted.map { $0 == controls.muted } ?? true
        return volumeMatches && muteMatches
    }

    /// Saves Mic Mute's state, writing only what changed: it runs on every change an input
    /// reports, and each write wakes everything that follows the settings.
    func save() {
        if defaults.object(forKey: MicMuteKey.isOn) as? Bool != isMicMuted {
            defaults.set(isMicMuted, forKey: MicMuteKey.isOn)
        }
        store(saved, forKey: MicMuteKey.saved)
        store(owed, forKey: MicMuteKey.owed)
    }

    private func store(_ states: [String: SavedInputState], forKey key: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(states), defaults.data(forKey: key) != data else { return }
        defaults.set(data, forKey: key)
    }
}

/// The inputs as Mic Mute last checked them.
struct CheckedInputs: Equatable {
    let uids: Set<String>
    /// The inputs with no controls that were in use.
    let uncontrolledInUse: Set<String>
    /// The inputs that were asked to be silent and weren't.
    let open: Set<String>
    let isUnreadable: Bool
}
