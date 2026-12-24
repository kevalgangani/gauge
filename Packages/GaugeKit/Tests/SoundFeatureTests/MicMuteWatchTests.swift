import CoreAudio
import Foundation
import GaugeCore
import SystemKit
import Testing

@testable import SoundFeature

/// While Mic Mute is on, "Muted" stays true for the microphones that come later too: each is watched from
/// the moment it connects, whether or not anything of Sound shows. 1.7.0 watched only those that were there.
@MainActor struct MicMuteWatchTests {
    init() { sound.goes(by: clock) }

    /// How a microphone comes while Mic Mute is on.
    enum Arrival: CaseIterable {
        case new
        /// Unplugged and back, which gives it another number.
        case back
        /// The same, and so fast that nobody saw it away.
        case backAtOnce
        /// There was none at all.
        case first

        var isBack: Bool { self == .back || self == .backAtOnce }
    }

    private static let later: AudioObjectID = 40

    private let sound = SampleSound()
    private let clock = ManualClock()
    private var hardware: FakeSoundHardware { sound.hardware }
    private var microphone: MicrophoneModel { sound.monitor.microphone }

    /// Mic Mute goes on, and then the microphone connects, already open.
    private func connect(_ arrival: Arrival, isShown: Bool) {
        if !isShown { sound.monitor.stop() }
        if arrival == .first { hardware.inputs = [] }
        sound.monitor.toggleMicMute()
        if arrival == .back {
            hardware.inputs = [SampleSound.macMicrophone]
            hardware.report()
        }
        if arrival == .backAtOnce { hardware.inputs = [SampleSound.macMicrophone] }
        let headset = SampleSound.headsetMicrophone
        hardware.inputs.append(
            AudioDevice(
                id: Self.later, uid: arrival.isBack ? headset.uid : "in-later", name: "Headset", transport: .usb,
                hasOutput: false, hasInput: true))
        hardware.inputVolumes[Self.later] = 0.6
        hardware.inputMutes[Self.later] = false
        hardware.report()
    }

    /// An app opens it. Only who watches this microphone hears of that.
    private func open() {
        hardware.inputVolumes[Self.later] = 0.5
        hardware.inputMutes[Self.later] = false
        hardware.report(Self.later)
    }

    @Test(arguments: Arrival.allCases, [true, false]) func oneThatComesIsMutedAndStaysSo(
        arrival: Arrival, isShown: Bool
    ) {
        connect(arrival, isShown: isShown)
        #expect(hardware.inputVolumes[Self.later] == 0 && hardware.inputMutes[Self.later] == true)
        for _ in 0..<3 {
            open()
            #expect(hardware.inputVolumes[Self.later] == 0 && microphone.isEverythingSilent)
        }
        #expect(microphone.warning == nil)
    }

    @Test(arguments: Arrival.allCases, [true, false]) func oneThatCannotBeMutedAgainIsWarnedAbout(
        arrival: Arrival, isShown: Bool
    ) {
        connect(arrival, isShown: isShown)
        hardware.refusingInputs = [Self.later]
        open()
        #expect(microphone.warning == .notMuted(["Headset"]) && !microphone.isEverythingSilent)
    }

    /// And it gets back what it came with. Then nobody watches the microphones for Mic Mute any more.
    @Test(arguments: Arrival.allCases, [true, false]) func afterwardsItIsAsItCame(arrival: Arrival, isShown: Bool) {
        let before = hardware.watched
        connect(arrival, isShown: isShown)
        sound.monitor.toggleMicMute()
        // One that was there before gets the level it had then.
        #expect(hardware.inputVolumes[Self.later] == (arrival.isBack ? 0.5 : 0.6))
        #expect(hardware.inputMutes[Self.later] == false)
        #expect(hardware.watched.count { $0 >= 10 } <= before.count { $0 >= 10 })
        open()
        #expect(hardware.inputVolumes[Self.later] == 0.5)
    }

    /// Those that left aren't watched any more. While the list can't be read, nobody has left.
    @Test func onlyThoseThatAreThereAreWatched() {
        sound.monitor.stop()
        sound.monitor.toggleMicMute()
        #expect(hardware.watched == [10, 13])
        hardware.listFails = true
        hardware.report()
        #expect(hardware.watched == [10, 13])
        hardware.listFails = false
        hardware.inputs = [SampleSound.macMicrophone]
        hardware.report()
        #expect(hardware.watched == [10])
    }

    /// The headset comes back in the middle of a call, open and in use. Nobody has unmuted it, so Mic Mute
    /// stays on, also where call apps may turn it off. They still may once it was silent.
    @Test func oneThatComesBackDuringACallTurnsNothingOff() {
        microphone.allowsCallAppsToUnmute = true
        hardware.recording = [Self.later]
        connect(.back, isShown: true)
        #expect(microphone.isMicMuted && hardware.inputVolumes[Self.later] == 0)
        open()
        #expect(!microphone.isMicMuted)
    }

    /// Mic Mute went off while the headset was away and nothing of Sound shows. It still gets its level back.
    @Test func oneThatWasAwayGetsItsLevelBackThoughNothingShows() {
        sound.monitor.stop()
        sound.monitor.toggleMicMute()
        hardware.inputs = [SampleSound.macMicrophone]
        hardware.report()
        sound.monitor.toggleMicMute()
        hardware.inputs = [SampleSound.macMicrophone, SampleSound.headsetMicrophone]
        hardware.report()
        #expect(hardware.inputVolumes == [10: 0.7, 13: 0.5])
        #expect(hardware.watched.isEmpty)
    }

    /// It comes back while Mic Mute is on again, and an app opens it. It is still owed the level it had.
    @Test func oneThatIsOwedItsLevelGetsItAlsoLater() {
        sound.monitor.toggleMicMute()
        hardware.inputs = [SampleSound.macMicrophone]
        hardware.report()
        for _ in 0..<2 { sound.monitor.toggleMicMute() }
        hardware.inputs = [SampleSound.macMicrophone, SampleSound.headsetMicrophone]
        hardware.report()
        hardware.refusingInputs = [13]
        (hardware.inputVolumes[13], hardware.inputMutes[13]) = (0.4, false)
        hardware.report(13)
        hardware.refusingInputs = []
        sound.monitor.toggleMicMute()
        #expect(hardware.inputVolumes == [10: 0.7, 13: 0.5])
    }

    // MARK: What a call app does

    /// A call app sets the level by itself, and so may somebody in System Settings. That is no button that was
    /// pressed to speak: only the microphone's own mute switch going off is. One without a switch has nothing
    /// but its level.
    @Test(arguments: [true, false]) func onlyTheSwitchEndsItWhereThereIsOne(hasSwitch: Bool) {
        microphone.allowsCallAppsToUnmute = true
        if !hasSwitch { hardware.inputMutes[13] = nil }
        sound.monitor.toggleMicMute()
        hardware.recording = [13]
        for level: Float in [0.4, 0.8, 1] where microphone.isMicMuted {
            hardware.inputVolumes[13] = level
            hardware.report(13)
            #expect(microphone.isMicMuted == hasSwitch)
            #expect(hardware.inputVolumes[13] == (hasSwitch ? 0 : 0.5))
        }
        hardware.inputMutes[13] = false
        hardware.report(13)
        #expect(!microphone.isMicMuted && hardware.inputVolumes == [10: 0.7, 13: 0.5])
    }

    /// Its switch can be set and refuses: it reads off all the time, and only the level is at 0. That it is off
    /// says nothing then, so no call may end Mic Mute by just beginning. The other one's switch still can.
    @Test func aSwitchThatNeverWentOnIsNotOneThatWentOff() {
        microphone.allowsCallAppsToUnmute = true
        hardware.refusingSwitches = [13]
        sound.monitor.toggleMicMute()
        #expect(hardware.inputVolumes == [10: 0, 13: 0] && hardware.inputMutes == [10: true, 13: false])
        hardware.recording = [10, 13]
        hardware.report()
        clock.advance(60)
        hardware.report()
        #expect(microphone.isMicMuted)
        hardware.inputVolumes[13] = 0.4
        hardware.report(13)
        #expect(microphone.isMicMuted && hardware.inputVolumes[13] == 0)
        hardware.inputMutes[10] = false
        hardware.report(10)
        #expect(!microphone.isMicMuted)
    }

    /// One microphone refuses, so Mic Mute tries again by itself, and finds that a call app has opened the
    /// other one. It is off then, and what can't be read any more is no warning of Mic Mute.
    @Test func aRetryThatFindsItEndedWarnsOfNothing() {
        microphone.allowsCallAppsToUnmute = true
        hardware.refusingInputs = [13]
        sound.monitor.toggleMicMute()
        #expect(microphone.warning != nil)
        hardware.recording = [10]
        (hardware.inputVolumes[10], hardware.inputMutes[10]) = (0.4, false)
        microphone.onMicMuteChanged = { [hardware] _ in hardware.listFails = true }
        clock.advance(MicrophoneModel.muteRetries[0])
        #expect(!microphone.isMicMuted && microphone.warning == nil)
    }

    // MARK: Only Mic Mute

    /// The shortcut while nothing of Sound runs: the microphone in use stays, whatever was chosen, and
    /// whatever has the first place by priority. Once Sound runs, the chosen one is used.
    @Test(arguments: [true, false]) func theShortcutChangesOnlyMicMute(byPriority: Bool) async throws {
        sound.monitor.inputPriority.isEnabled = byPriority
        sound.monitor.inputPriority.move("in-13", to: 0)
        if !byPriority { microphone.select(SampleSound.headsetMicrophone) }
        sound.monitor.stop()
        hardware.inputs = [SampleSound.macMicrophone]
        hardware.defaultInputID = 10
        sound.monitor.toggleMicMute()
        hardware.inputs = [SampleSound.input(14, "Webcam", .usb), SampleSound.headsetMicrophone]
        hardware.inputs.append(SampleSound.macMicrophone)
        hardware.inputVolumes[14] = 0.9
        for _ in 0..<2 { sound.monitor.toggleMicMute() }
        // As long as a switch by priority takes.
        if byPriority { try await Task.sleep(for: .seconds(DevicePriorityModel.switchDelay * 2)) }
        #expect(hardware.defaultInputID == 10)
        sound.monitor.stop()
        sound.monitor.start(sampler: Sampler(interval: .seconds(60)))
        if !byPriority { #expect(hardware.defaultInputID == 13) }
    }

    // MARK: Checked anew

    /// It comes back at once, under another number, and nobody saw it away. Mic Mute tries it as often as any
    /// other that comes, though it was given up before.
    @Test func oneThatComesBackAtOnceIsTriedAnew() {
        hardware.refusingInputs = [13]
        sound.monitor.toggleMicMute()
        clock.advance(60)
        #expect(microphone.warning == .notMuted(["AirPods Pro"]))
        let writes = hardware.inputWrites
        hardware.inputVolumes[Self.later] = 0.5
        hardware.inputMutes[Self.later] = false
        hardware.refusingInputs = [Self.later]
        let headset = SampleSound.headsetMicrophone
        hardware.inputs = [
            SampleSound.macMicrophone,
            AudioDevice(
                id: Self.later, uid: headset.uid, name: headset.name, transport: .bluetooth, hasOutput: false,
                hasInput: true),
        ]
        hardware.report()
        // By now its driver does as it is told.
        hardware.refusingInputs = []
        clock.advance(MicrophoneModel.muteRetries[0])
        #expect(hardware.inputWrites > writes && hardware.inputVolumes[Self.later] == 0)
        #expect(microphone.warning == nil)
    }

    // MARK: Opened by a call app

    /// The headset was silent. A call app opens it, which turns Mic Mute off, and it stays open. Mic Mute on
    /// and off again, right away or later, leaves it open too.
    @Test(arguments: [0.0, 60]) func oneThatACallAppOpenedStaysOpen(pause: Double) {
        microphone.allowsCallAppsToUnmute = true
        (hardware.inputVolumes[13], hardware.inputMutes[13]) = (0, true)
        sound.monitor.toggleMicMute()
        hardware.recording = [13]
        (hardware.inputVolumes[13], hardware.inputMutes[13]) = (0.4, false)
        hardware.report(13)
        #expect(!microphone.isMicMuted && hardware.inputVolumes[13] == 0.4)
        clock.advance(pause)
        hardware.recording = []
        sound.monitor.toggleMicMute()
        #expect(microphone.areAllSilent)
        sound.monitor.toggleMicMute()
        #expect(hardware.inputVolumes == [10: 0.7, 13: 0.4] && hardware.inputMutes == [10: false, 13: false])
    }
}
