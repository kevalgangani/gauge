import CoreAudio
import Foundation
import SystemKit

/// Mic Mute: silences every input, keeps them silent, and puts each back exactly as it was.
///
/// - **Muting.** Each input's mute switch goes on and its level to 0: on many Macs the switch
///   alone doesn't stop capture. What each was before is saved first, once, so another app
///   raising a level meanwhile doesn't change what comes back. An input that is already silent,
///   such as a headset muted by its own button, needs nothing yet, but is muted like the others
///   when it is opened later: every microphone means every one.
/// - **Checking.** Every input is read back. One that isn't silent (a slow or stubborn driver)
///   is named in a warning and tried again after 0.25, 1, 3 and 8 seconds. A level raised by
///   another app while Mic Mute is on is put back to 0, and new inputs are muted as they come.
///   An input that reads live straight after being muted, ``refusalLimit`` times in a row (a
///   virtual driver that ignores the controls), isn't muted again on each change it reports:
///   every write makes it report another change, so it would never settle. An input with no
///   controls at all is only warned about while something records from it or it is the default.
/// - **Restoring.** Each input gets its saved mute and level back, read back and retried after
///   0.25 and 1 second. An input unplugged meanwhile gets its levels back when it returns. One
///   that was silent before is left as it is, which is silent: turning Mic Mute off never opens it.
/// - **Relaunch.** Mic Mute stays on across a relaunch, with what it saved.
/// - **Call apps.** Optionally, a call app unmuting a microphone it is recording from (its own
///   mute button) turns Mic Mute off everywhere, and that microphone stays open.
extension MicrophoneModel {
    /// The waits before each retry of muting.
    static let muteRetries: [TimeInterval] = [0.25, 1, 3, 8]
    /// The waits before each retry of restoring.
    static let restoreRetries: [TimeInterval] = [0.25, 1]
    /// How long after a write a driver may still get to it: a little longer than the last retry.
    static let slowestDriver: TimeInterval = 2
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
        let devices = hardware.devices(.input)
        let present = Set(devices.map(\.uid))
        let changed = saved.filter { !$0.value.isSilent }
        for (uid, state) in changed where !present.contains(uid) { owed[uid] = state }
        let restoring = changed.filter { present.contains($0.key) }
        // One that was silent before is left alone. Opened since, it may still have to go silent again.
        for device in devices where !readsAsSilent(device) {
            guard let state = saved[device.uid], state.isSilent else { continue }
            returning[device.uid] = ReturningInput(state: state, until: now + driverDelay, wasSilent: false)
        }
        saved = [:]
        confirmed = []
        refusals = [:]
        warning = nil
        isMicMuted = false
        save()
        arrivingLate = [:]
        restore(restoring, attempt: 0)
        onMicMuteChanged?(false)
    }

    /// Silences every input in `devices`, saving each one's state first.
    /// An input that keeps refusing is skipped unless `retrying` (a timed retry, which is bounded).
    func enforceMute(_ devices: [AudioDevice], retrying: Bool = false) {
        let recording = allowsCallAppsToUnmute ? hardware.recordingDevices() : []
        for device in devices {
            let controls = controls(device)
            if saved[device.uid] == nil { saved[device.uid] = stateBefore(device, controls) }
            if confirmed.contains(device.id), isReopened(controls), recording.contains(device.id),
                !isLateArrival(device, controls)
            {
                // A call app's own unmute: hand the microphones back.
                toggleMicMute()
                return
            }
            if isSilent(controls) { refusals[device.uid] = nil }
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
        confirmed.formUnion(devices.filter { isSilent(controls($0)) }.map(\.id))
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
            if attempt == 0 {
                returning[uid] = ReturningInput(
                    state: state, until: now + driverDelay, wasSilent: readsAsSilent(device))
            }
            write(state, to: device)
            if !matches(state, controls(device)) { failed[uid] = state }
        }
        noteReturned(devices)
        save()
        guard !failed.isEmpty else { return }
        guard attempt < Self.restoreRetries.count else {
            warning = .notRestored(devices.filter { failed[$0.uid] != nil }.map(\.name))
            for uid in failed.keys { returning[uid] = nil }
            observeInputsWhileMuted(devices)
            return
        }
        let generation = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.restoreRetries[attempt]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isMicMuted, self.generation == generation else { return }
                // Not where somebody has set another level since.
                self.restore(failed.filter { self.returning[$0.key] != nil }, attempt: attempt + 1)
            }
        }
    }

    /// While Mic Mute is off: inputs unplugged while it was on get their levels back when they return.
    func settleAfterMute(_ devices: [AudioDevice]) {
        noteReturned(devices)
        let back = owed.filter { uid, _ in devices.contains { $0.uid == uid } }
        guard !back.isEmpty else { return }
        for uid in back.keys { owed[uid] = nil }
        restore(back, attempt: 0)
    }

    // MARK: - Slow drivers

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// What `device` was before Mic Mute. When it went off only a moment ago, that can still be on its way
    /// back, and the silence it reads isn't what it was.
    private func stateBefore(_ device: AudioDevice, _ controls: Controls) -> SavedInputState {
        if let input = returning.removeValue(forKey: device.uid), input.until > now,
            !input.wasSilent || isPart(controls, of: input.state)
        {
            arrivingLate[device.uid] = now + driverDelay
            return input.state
        }
        return SavedInputState(wasMuted: controls.muted, volume: controls.volume)
    }

    /// Forgets the inputs that are back, or never will be. What one reads after that is somebody's wish.
    private func noteReturned(_ devices: [AudioDevice]) {
        for (uid, input) in returning {
            let controls = devices.first { $0.uid == uid }.map(controls)
            if input.until <= now || (input.wasSilent && controls.map { matches(input.state, $0) } == true) {
                returning[uid] = nil
            } else if controls.map(isSilent) == true {
                returning[uid]?.wasSilent = true
            }
        }
    }

    /// Whether what `device` reads is that state arriving, and no call app that opens it.
    private func isLateArrival(_ device: AudioDevice, _ controls: Controls) -> Bool {
        guard let until = arrivingLate[device.uid], until > now, let state = saved[device.uid] else { return false }
        return isPart(controls, of: state)
    }

    /// Whether `controls` can be `state` arriving bit by bit on an input that is silent.
    private func isPart(_ controls: Controls, of state: SavedInputState) -> Bool {
        let volume = controls.volume ?? 0
        return (volume == 0 || abs(volume - (state.volume ?? 0)) < 0.005)
            && (controls.muted == true || controls.muted == state.wasMuted)
    }

    // MARK: - Watching

    /// While Mic Mute is on, every input is watched from when it connects until it leaves, so a level raised
    /// elsewhere is caught. The list is watched too, or the first one would come unseen. After Mic Mute that
    /// goes on for the inputs that aren't back yet.
    func observeInputsWhileMuted(_ devices: [AudioDevice]) {
        var wanted: [String: AudioObjectID?] = [:]
        if isMicMuted || !owed.isEmpty { wanted["micMute"] = .some(nil) }
        // The id belongs to it: one that comes back has another.
        for device in devices where isMicMuted || returning[device.uid] != nil {
            wanted["micMute.\(device.uid).\(device.id)"] = device.id
        }
        // A list that can't be read says nothing about who left.
        if !isMicMuted || !hardware.lastListFailed {
            for key in mutedObservers.subtracting(wanted.keys) { hardware.stopObserving(key: key) }
            mutedObservers.formIntersection(wanted.keys)
        }
        for (key, device) in wanted where mutedObservers.insert(key).inserted {
            hardware.observe(key: key, device: device, scope: .input) { [weak self] in self?.inputsChanged() }
        }
    }

    /// Whether or not anything of Sound runs.
    private func inputsChanged() {
        let devices = hardware.devices(.input)
        if isMicMuted { enforceMute(devices) } else { settleAfterMute(devices) }
        observeInputsWhileMuted(devices)
        verifyMuteIfInputsChanged(devices)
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

    private func isReopened(_ controls: Controls) -> Bool {
        controls.muted == false || (controls.volume ?? 0) > Self.reopenedLevel
    }

    private func silence(_ device: AudioDevice, _ controls: Controls) {
        let writesMute = controls.muted == false
        let writesVolume = controls.volume.map { $0 != 0 } ?? false
        guard writesMute || writesVolume else { return }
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
