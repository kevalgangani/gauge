import CoreAudio
import Foundation
import SystemKit
import Testing

@testable import SoundFeature

/// Pins Mic Mute on random ways: turned on and off, with microphones that come and go, apps that open them,
/// calls whose app may turn it off, people who set their levels, drivers that take their time, and Sound
/// shown or not. Time goes by only when a test says so.
@MainActor struct MicMuteRandomTests {
    private struct Level: Equatable {
        var volume: Float
        var isMuted: Bool
        var isSilent: Bool { volume == 0 }
    }

    /// A made-up Mac with two microphones, and what somebody wants each of them to be without Mic Mute.
    @MainActor private final class Desk {
        let sound = SampleSound()
        private let clock = ManualClock()
        var hardware: FakeSoundHardware { sound.hardware }
        /// By uid.
        var wanted = [
            "in-10": Level(volume: 0.7, isMuted: false), "in-13": Level(volume: 0.5, isMuted: false),
        ]
        /// The headset as it was when it was unplugged.
        private var away: Level?
        private var lastID: AudioObjectID = 13
        var log: [String] = []
        /// Whether Mic Mute should be on, and how often a call app has turned it off.
        private(set) var isOn = false
        private(set) var endedByCallApps = 0
        private var isInCall = false

        init(callAppsMay: Bool) {
            sound.goes(by: clock)
            sound.monitor.microphone.allowsCallAppsToUnmute = callAppsMay
        }

        func toggle() {
            log.append("toggle")
            isOn.toggle()
            sound.monitor.toggleMicMute()
        }

        /// An app starts or stops recording from every microphone there is.
        func call() {
            settle()
            isInCall.toggle()
            log.append("call \(isInCall)")
            noteCall()
            hardware.report()
        }

        private func noteCall() { hardware.recording = isInCall ? Set(hardware.inputs.map(\.id)) : [] }

        /// A driver has done what it was told within a second.
        func pass(_ seconds: Double) {
            log.append("\(seconds) s")
            clock.advance(min(seconds, 1))
            if seconds >= 1 { for _ in 0..<4 { hardware.settleInputs() } }
            clock.advance(max(seconds - 1, 0))
        }

        func level(_ id: AudioObjectID) -> Level {
            Level(volume: hardware.inputVolumes[id] ?? -1, isMuted: hardware.inputMutes[id] ?? false)
        }

        private func set(_ level: Level, _ id: AudioObjectID) {
            hardware.inputVolumes[id] = level.volume
            hardware.inputMutes[id] = level.isMuted
        }

        /// Somebody sets a level, by a button or in System Settings; or an app opens it while Mic Mute is on.
        func change(_ level: Level, of device: AudioDevice) {
            // While a driver still has something to do, nobody could tell this from it.
            if !sound.monitor.microphone.writes.isEmpty { clock.advance(MicrophoneModel.slowestDriver) }
            log.append("\(device.uid) set to \(level)")
            if !isOn { wanted[device.uid] = level }
            set(level, device.id)
            hardware.report(device.id)
            guard isOn, isInCall, !level.isSilent, sound.monitor.microphone.allowsCallAppsToUnmute,
                !sound.monitor.microphone.isMicMuted
            else { return }
            // The call app has turned Mic Mute off. What it opened stays open, or gets the level it had.
            isOn = false
            endedByCallApps += 1
            if wanted[device.uid]?.isSilent == true { wanted[device.uid] = level }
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
                noteCall()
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

        /// Every driver does what it was told, and those that had anything to do are done with it.
        func settle() {
            guard hardware.isBusy else { return }
            for _ in 0..<4 { hardware.settleInputs() }
            clock.advance(MicrophoneModel.slowestDriver)
        }

        /// What isn't as it should be once every driver has done what it was told.
        var problems: [String] {
            let isMuted = sound.monitor.microphone.isMicMuted
            guard isMuted == isOn else { return ["Mic Mute is \(isMuted)"] }
            return hardware.inputs.compactMap { device in
                let level = level(device.id)
                let isRight = isMuted ? level.isSilent : level == wanted[device.uid]
                return isRight ? nil : "\(device.uid) is \(level), muted \(isMuted)"
            }
        }
    }

    /// One of the things that can happen, on `desk`.
    private func happen(on desk: Desk, isSlow: Bool, _ dice: inout Dice) {
        switch Int.random(in: 0..<12, using: &dice) {
        case 0..<4: desk.toggle()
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
        case 9: desk.call()
        case 10: desk.pass([0.1, 0.3, 1, 2, 10].randomElement(using: &dice) ?? 0)
        default: desk.show(Bool.random(using: &dice))
        }
    }

    private func problems(seed: Int, isSlow: Bool, callAppsMay: Bool, ended: inout Int) -> [String] {
        var dice = Dice(state: UInt64(seed))
        let desk = Desk(callAppsMay: callAppsMay)
        defer { ended += desk.endedByCallApps }
        for _ in 0..<30 {
            happen(on: desk, isSlow: isSlow, &dice)
            guard !isSlow || Int.random(in: 0..<4, using: &dice) == 0 else { continue }
            desk.settle()
            let problems = desk.problems
            if !problems.isEmpty { return ["seed \(seed): \(problems), after \(desk.log.suffix(8))"] }
        }
        return []
    }

    /// On, every microphone there is silent. Off, each is what somebody wanted it to be. And it goes off only
    /// when somebody turns it off, or a call app that may.
    @Test(arguments: [true, false], [true, false]) func everyMicrophoneIsAsItShouldBe(
        isSlow: Bool, callAppsMay: Bool
    ) {
        var (found, ended) = ([String](), 0)
        // Twenty times as many pass too.
        for seed in 0..<400 {
            found += problems(seed: seed, isSlow: isSlow, callAppsMay: callAppsMay, ended: &ended)
        }
        #expect(found.isEmpty, "\(found.count): \(found.prefix(3))")
        #expect((ended > 20) == callAppsMay, "\(ended)")
    }
}
