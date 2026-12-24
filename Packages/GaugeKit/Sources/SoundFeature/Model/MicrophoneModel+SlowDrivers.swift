import CoreAudio
import Foundation
import SystemKit

/// What Mic Mute told an input last, while a slow driver may still get to it.
struct InputWrite {
    /// What it was told to be: silent, or what it was before.
    let target: SavedInputState
    /// What it read then. While it still does, it hasn't got to anything.
    let before: SavedInputState
    /// When it no longer can, in seconds since the Mac started.
    let until: TimeInterval
    /// Whether nothing older was still on its way. Then reading `target` means that it is done. Otherwise
    /// what it reads proves nothing until the time is over.
    let isOnly: Bool
}

/// A driver may take its time. Mic Mute goes on and off meanwhile, and what an input reads can be older than
/// what it was told: neither what it was before, nor a call app that opens it.
extension MicrophoneModel {
    private var now: TimeInterval { clock() }

    /// `device` was just told to be `target`. Quick drivers have done it by now.
    func noteWrite(_ target: SavedInputState, to device: AudioDevice, before: Controls) {
        // Told the same again, it has no more to do than before.
        let isOnly = writes[device.uid].map { $0.until <= now || ($0.isOnly && $0.target == target) } ?? true
        let isDone = isOnly && matches(target, controls(device))
        writes[device.uid] =
            isDone
            ? nil
            : InputWrite(
                target: target, before: SavedInputState(before), until: now + Self.slowestDriver, isOnly: isOnly)
    }

    /// Forgets what the inputs have done, or never will do. What one reads after that is somebody's wish.
    func noteDone(_ devices: [AudioDevice]) {
        for (uid, write) in writes {
            let device = devices.first { $0.uid == uid }
            let isDone = write.isOnly && device.map { matches(write.target, controls($0)) } == true
            if write.until <= now || isDone { writes[uid] = nil }
        }
    }

    /// What `device` was before Mic Mute. When it went off only a moment ago, that can still be on its way
    /// back, and what it reads is something older.
    ///
    /// One doubt is left: somebody who mutes it by hand in the two seconds that a slow driver has looks just
    /// like Mic Mute's own silence, arriving late. It then gets the level back that it had before.
    func stateBefore(_ device: AudioDevice, _ controls: Controls) -> SavedInputState {
        // It was away when Mic Mute went off, and is silent since.
        if let state = owed.removeValue(forKey: device.uid), readsAsSilent(device) { return state }
        if let write = writes[device.uid],
            write.target.isSilent || !write.isOnly || SavedInputState(controls) == write.before
                || isPart(controls, of: write.target)
        {
            return write.target
        }
        return SavedInputState(controls)
    }

    /// Whether what `device` reads is what it was before, arriving only now, and no call app that opens it.
    func isLateArrival(_ device: AudioDevice, _ controls: Controls) -> Bool {
        guard let write = writes[device.uid], !write.isOnly || !write.target.isSilent, let state = saved[device.uid]
        else { return false }
        return isPart(controls, of: state)
    }

    /// Whether `controls` can be `state` arriving bit by bit on an input that is silent.
    private func isPart(_ controls: Controls, of state: SavedInputState) -> Bool {
        let volume = controls.volume ?? 0
        return (volume == 0 || abs(volume - (state.volume ?? 0)) < 0.005)
            && (controls.muted == true || controls.muted == state.wasMuted)
    }
}

extension SavedInputState {
    /// What an input reads now.
    fileprivate init(_ controls: MicrophoneModel.Controls) {
        self.init(wasMuted: controls.muted, volume: controls.volume)
    }
}
