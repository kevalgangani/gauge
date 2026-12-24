import CoreAudio
import SystemKit

@testable import SoundFeature

/// The outputs and the microphone of the design's boards. It takes no changes, like the other readers.
@MainActor final class MadeUpAudio: SoundHardware {
    let isReadable: Bool

    init(isReadable: Bool) { self.isReadable = isReadable }

    var lastListFailed: Bool { !isReadable }

    func devices(_ scope: AudioScope) -> [AudioDevice] {
        func device(_ id: AudioObjectID, _ name: String, _ transport: AudioTransport) -> AudioDevice {
            AudioDevice(
                id: id, uid: "\(id)", name: name, transport: transport, hasOutput: scope == .output,
                hasInput: scope == .input)
        }
        guard isReadable else { return [] }
        return scope == .output
            ? [
                device(3, "AirPods Pro", .bluetooth), device(1, "MacBook Pro Speakers", .builtIn),
                device(5, "Studio Display", .thunderbolt),
            ] : [device(10, "MacBook Pro Microphone", .builtIn)]
    }

    func defaultDevice(_ scope: AudioScope) -> AudioObjectID? { scope == .output ? 3 : 10 }
    func volume(_ id: AudioObjectID, scope: AudioScope) -> Float? { scope == .output ? 0.45 : 0.7 }
    func isMuted(_ id: AudioObjectID, scope: AudioScope) -> Bool? { false }
    func canSetVolume(_ id: AudioObjectID, scope: AudioScope) -> Bool { true }
    func canMute(_ id: AudioObjectID, scope: AudioScope) -> Bool { true }
    func isHeadphones(_ device: AudioDevice) -> Bool { device.id == 3 }
    func soundEffectsDevice() -> AudioObjectID? { 1 }
    func recordingDevices() -> Set<AudioObjectID> { [] }
    func displayVolume(_ device: AudioDevice) -> Float? { nil }

    func setDefaultDevice(_ id: AudioObjectID, scope: AudioScope) throws {}
    func setVolume(_ volume: Float, _ id: AudioObjectID, scope: AudioScope) throws {}
    func setMuted(_ muted: Bool, _ id: AudioObjectID, scope: AudioScope) throws {}
    func setSoundEffectsDevice(_ id: AudioObjectID) throws {}
    func setDisplayVolume(_ volume: Float, _ device: AudioDevice) -> Bool { false }
    func observe(key: String, device: AudioObjectID?, scope: AudioScope, onChange: @escaping @MainActor () -> Void) {}
    func stopObserving(key: String) {}
}
