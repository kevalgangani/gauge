import CoreAudio
import Foundation
import Testing

@testable import SoundFeature

/// A driver may take its time, or refuse, while Mic Mute goes on and off. Every microphone still gets the
/// level it had, and none is watched for good.
@MainActor struct MicMuteSlowDriverTests {
    private let sound = SampleSound()
    private let clock = ManualClock()
    private var hardware: FakeSoundHardware { sound.hardware }
    private var microphone: MicrophoneModel { sound.monitor.microphone }

    init() { sound.goes(by: clock) }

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

    /// The silence is written right after the old level, though the microphone still reads silent. So it is
    /// open for a moment and not until the driver has said that it is.
    @Test func offAndOnAgainIsSilentWithoutBeingTold() {
        sound.monitor.toggleMicMute()
        hardware.isSlow = true
        for _ in 0..<2 { sound.monitor.toggleMicMute() }
        hardware.settleInputs(saying: false)
        #expect(microphone.areAllSilent)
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

    /// The old level that arrives late is no call app that opens the microphone. Once the driver has had its
    /// time, a call app that opens it at just that level is one.
    @Test func aLevelThatArrivesLateIsNoCallApp() {
        microphone.allowsCallAppsToUnmute = true
        hardware.recording = [10]
        sound.monitor.toggleMicMute()
        hardware.isSlow = true
        for _ in 0..<2 { sound.monitor.toggleMicMute() }
        for _ in 0..<3 { hardware.settleInputs() }
        #expect(microphone.isMicMuted && microphone.areAllSilent)
        clock.advance(MicrophoneModel.slowestDriver)
        hardware.settleInputs()
        (hardware.inputVolumes[10], hardware.inputMutes[10]) = (0.7, false)
        hardware.report(10)
        #expect(!microphone.isMicMuted)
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

    /// A retry gives the driver its time anew. It has more than one thing to do, and nobody says when it is
    /// done: Gauge looks again once that time is over too.
    @Test func afterARetryNoneIsWatchedForGoodEither() {
        sound.monitor.stop()
        sound.monitor.toggleMicMute()
        hardware.isSlow = true
        for _ in 0..<3 { sound.monitor.toggleMicMute() }
        clock.advance(MicrophoneModel.restoreRetries[0])
        hardware.settleInputs(saying: false)
        #expect(!hardware.watched.isEmpty)
        clock.advance(MicrophoneModel.slowestDriver)
        #expect(hardware.watched.isEmpty && microphone.writes.isEmpty)
        #expect(hardware.inputVolumes == [10: 0.7, 13: 0.5])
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
}
