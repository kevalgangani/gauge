import CoreAudio
import Foundation
import SystemKit
import Testing

@testable import SoundFeature

/// Pins Mic Mute on random ways: turned on and off, with microphones that come and go, apps that open them,
/// people who set their levels, drivers that take their time, and Sound shown or not.
@MainActor struct MicMuteRandomTests {
    private struct Level: Equatable {
        var volume: Float
        var isMuted: Bool
        var isSilent: Bool { volume == 0 }
    }

    /// A made-up Mac with two microphones, and what somebody wants each of them to be without Mic Mute.
    @MainActor private final class Desk {
        let sound = SampleSound()
        var hardware: FakeSoundHardware { sound.hardware }
        /// By uid.
        var wanted = ["in-10": Level(volume: 0.7, isMuted: false), "in-13": Level(volume: 0.5, isMuted: false)]
        /// The headset as it was when it was unplugged.
        private var away: Level?
        private var lastID: AudioObjectID = 13
        var log: [String] = []

        func level(_ id: AudioObjectID) -> Level {
            Level(volume: hardware.inputVolumes[id] ?? -1, isMuted: hardware.inputMutes[id] ?? false)
        }

        private func set(_ level: Level, _ id: AudioObjectID) {
            hardware.inputVolumes[id] = level.volume
            hardware.inputMutes[id] = level.isMuted
        }

        /// Somebody sets a level, by a button or in System Settings; or an app opens it while Mic Mute is on.
        func change(_ level: Level, of device: AudioDevice) {
            log.append("\(device.uid) set to \(level)")
            if !sound.monitor.microphone.isMicMuted { wanted[device.uid] = level }
            set(level, device.id)
            hardware.report(device.id)
        }

        func plug() {
            if let away {
                lastID += 1
                log.append("headset back as \(lastID), \(away)")
                hardware.inputs.append(
                    AudioDevice(
                        id: lastID, uid: "in-13", name: "Headset", transport: .bluetooth, hasOutput: false,
                        hasInput: true))
                set(away, lastID)
                self.away = nil
            } else {
                log.append("headset away")
                away = level(lastID)
                hardware.inputs.removeAll { $0.uid == "in-13" }
            }
            hardware.report()
        }

        /// Whether anything of Sound shows, in the menu bar or open.
        func show(_ isShown: Bool) {
            log.append("shown \(isShown)")
            if isShown { sound.monitor.microphone.start() } else { sound.monitor.stop() }
        }

        func settle() { for _ in 0..<4 { hardware.settleInputs() } }

        /// What isn't as it should be once every driver has done what it was told.
        var problems: [String] {
            let microphone = sound.monitor.microphone
            return hardware.inputs.compactMap { device in
                let level = level(device.id)
                let isRight = microphone.isMicMuted ? level.isSilent : level == wanted[device.uid]
                return isRight ? nil : "\(device.uid) is \(level), muted \(microphone.isMicMuted)"
            }
        }
    }

    /// One of the things that can happen, on `desk`.
    private func happen(on desk: Desk, isSlow: Bool, _ dice: inout Dice) {
        switch Int.random(in: 0..<10, using: &dice) {
        case 0..<4:
            desk.log.append("toggle")
            desk.sound.monitor.toggleMicMute()
        case 4, 5:
            guard let device = desk.hardware.inputs.randomElement(using: &dice) else { return }
            let isSilent = Int.random(in: 0..<4, using: &dice) == 0
            desk.settle()
            desk.change(Level(volume: isSilent ? 0 : 0.4, isMuted: isSilent), of: device)
        case 6:
            desk.settle()
            desk.plug()
        case 7: desk.hardware.isSlow = isSlow && Bool.random(using: &dice)
        case 8: desk.hardware.settleInputs(Int.random(in: 0..<5, using: &dice))
        default: desk.show(Bool.random(using: &dice))
        }
    }

    private func problems(seed: Int, isSlow: Bool) -> [String] {
        var dice = Dice(state: UInt64(seed))
        let desk = Desk()
        for _ in 0..<30 {
            happen(on: desk, isSlow: isSlow, &dice)
            guard !isSlow || Int.random(in: 0..<4, using: &dice) == 0 else { continue }
            desk.settle()
            let problems = desk.problems
            if !problems.isEmpty { return ["seed \(seed): \(problems), after \(desk.log.suffix(8))"] }
        }
        return []
    }

    /// On, every microphone there is silent. Off, each is what somebody wanted it to be.
    @Test(arguments: [true, false]) func everyMicrophoneIsAsItShouldBe(isSlow: Bool) {
        // Twenty times as many pass too.
        let found = (0..<400).flatMap { problems(seed: $0, isSlow: isSlow) }
        #expect(found.isEmpty, "\(found.count): \(found.prefix(3))")
    }
}
