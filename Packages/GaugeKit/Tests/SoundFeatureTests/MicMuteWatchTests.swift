import CoreAudio
import Foundation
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

    // MARK: A slow driver

    /// Off and at once on again, while the old level is still on its way back. What counts as "before" is that
    /// level, not the silence it still reads.
    @Test(arguments: [0, 1, 2, 3]) func offAndOnAgainKeepsTheLevelFromBefore(done: Int) {
        sound.monitor.toggleMicMute()
        hardware.isSlow = true
        sound.monitor.toggleMicMute()
        hardware.settleInputs(done)
        sound.monitor.toggleMicMute()
        for _ in 0..<3 { hardware.settleInputs() }
        #expect(microphone.isMicMuted && microphone.areAllSilent)
        sound.monitor.toggleMicMute()
        for _ in 0..<3 { hardware.settleInputs() }
        #expect(hardware.inputVolumes[10] == 0.7 && hardware.inputVolumes[13] == 0.5)
        #expect(hardware.inputMutes[10] == false && hardware.inputMutes[13] == false)
    }

    /// It is slow from the beginning: it still reads the old level when that is put back, and the silence
    /// arrives after that.
    @Test(arguments: 0...8) func theSilenceThatArrivesLateIsNotTheLevelFromBefore(done: Int) {
        hardware.isSlow = true
        for _ in 0..<2 { sound.monitor.toggleMicMute() }
        hardware.settleInputs(done)
        sound.monitor.toggleMicMute()
        for _ in 0..<3 { hardware.settleInputs() }
        #expect(microphone.isMicMuted && microphone.areAllSilent)
        sound.monitor.toggleMicMute()
        for _ in 0..<3 { hardware.settleInputs() }
        #expect(hardware.inputVolumes == [10: 0.7, 13: 0.5] && hardware.inputMutes == [10: false, 13: false])
    }

    /// Off, turned down elsewhere, and on again: what counts is what it was turned to.
    @Test(arguments: [0.3, 0] as [Float]) func aLevelSetElsewhereMeanwhileIsTheOneFromBefore(level: Float) {
        for _ in 0..<2 { sound.monitor.toggleMicMute() }
        hardware.inputVolumes[10] = level
        hardware.inputMutes[10] = level == 0
        hardware.report()
        for _ in 0..<2 { sound.monitor.toggleMicMute() }
        #expect(hardware.inputVolumes == [10: level, 13: 0.5] && hardware.inputMutes[10] == (level == 0))
    }

    /// The driver never did what it was told, and somebody set another level by hand. That is what counts.
    @Test func aLevelThatNeverCameBackIsNotTheOneFromBefore() {
        sound.monitor.toggleMicMute()
        hardware.refusingInputs = [10]
        sound.monitor.toggleMicMute()
        hardware.refusingInputs = []
        hardware.inputVolumes[10] = 0.3
        hardware.inputMutes[10] = false
        for _ in 0..<2 { sound.monitor.toggleMicMute() }
        #expect(hardware.inputVolumes == [10: 0.3, 13: 0.5])
    }

    /// The old level that arrives late is no call app that opens the microphone. After a while it is.
    @Test(arguments: [true, false]) func aLevelThatArrivesLateIsNoCallApp(isInTime: Bool) {
        microphone.allowsCallAppsToUnmute = true
        hardware.recording = [10]
        sound.monitor.toggleMicMute()
        hardware.isSlow = true
        sound.monitor.toggleMicMute()
        if !isInTime { clock.advance(MicrophoneModel.slowestDriver) }
        sound.monitor.toggleMicMute()
        for _ in 0..<3 { hardware.settleInputs() }
        #expect(microphone.isMicMuted == isInTime && microphone.areAllSilent == isInTime)
    }

    /// Somebody moves the slider before the old level is back: theirs counts when Gauge tries again. The
    /// other microphone shows that it does.
    @Test func aLevelSetMeanwhileIsNotOverwritten() {
        sound.monitor.toggleMicMute()
        hardware.refusingInputs = [10, 13]
        sound.monitor.toggleMicMute()
        hardware.refusingInputs = []
        microphone.setVolume(0.2)
        #expect(hardware.inputVolumes == [10: 0.2, 13: 0])
        clock.advance(MicrophoneModel.restoreRetries[0])
        #expect(hardware.inputVolumes == [10: 0.2, 13: 0.5])
    }

    // MARK: Afterwards

    /// Once every microphone is back, or had its time to be, none of them is watched for Mic Mute, whether
    /// the driver was quick, slow or refused.
    @Test(arguments: ["quick", "slow", "slow from the beginning", "refuses", "silent before"])
    func afterwardsNoneIsWatched(driver: String) {
        sound.monitor.stop()
        if driver == "silent before" { (hardware.inputVolumes[13], hardware.inputMutes[13]) = (0, true) }
        hardware.isSlow = driver == "slow from the beginning"
        sound.monitor.toggleMicMute()
        hardware.isSlow = driver.hasPrefix("slow")
        if driver == "refuses" { hardware.refusingInputs = [10] }
        if driver == "silent before" {
            hardware.refusingInputs = [13]
            hardware.inputVolumes[13] = 0.4
            hardware.report(13)
        }
        sound.monitor.toggleMicMute()
        // The retry finds it back, and nobody says so.
        if driver == "slow" {
            hardware.isSlow = false
            hardware.settleInputs(saying: false)
            clock.advance(MicrophoneModel.restoreRetries[0])
            #expect(hardware.watched.isEmpty)
        }
        for _ in 0..<3 { hardware.settleInputs(saying: false) }
        clock.advance(MicrophoneModel.slowestDriver)
        #expect(hardware.watched.isEmpty, "\(hardware.watched)")
        #expect(microphone.writes.isEmpty)
    }

    /// The driver is slower than the first retry, so it is told the same twice. Once it has done that, it is
    /// back, and what somebody sets then counts.
    @Test func oneThatWasToldTwiceIsBackAllTheSame() {
        sound.monitor.stop()
        sound.monitor.toggleMicMute()
        hardware.isSlow = true
        sound.monitor.toggleMicMute()
        clock.advance(MicrophoneModel.restoreRetries[0])
        hardware.settleInputs()
        #expect(hardware.watched.isEmpty)
        hardware.isSlow = false
        (hardware.inputVolumes[10], hardware.inputMutes[10]) = (0, true)
        for _ in 0..<2 { sound.monitor.toggleMicMute() }
        #expect(hardware.inputVolumes == [10: 0, 13: 0.5])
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
