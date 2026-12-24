import CoreAudio
import Foundation
import GaugeTestSupport
import Testing

@testable import SoundFeature

/// "Mute every microphone" means every one, also one that was silent before and is opened later: a headset
/// muted by its own button, or an input somebody turned down to 0. 1.7.0 left those alone for good.
@MainActor struct MicMuteCoversAllTests {
    /// How a microphone was silent before Mic Mute.
    enum Silence: CaseIterable {
        /// By a button of its own, and without a level that could be set.
        case ownButton
        case levelAtZero
        case both
    }

    private static let headset: AudioObjectID = 13

    private let sound = SampleSound()
    private var hardware: FakeSoundHardware { sound.hardware }
    private var microphone: MicrophoneModel { sound.monitor.microphone }

    private var isHeadsetOpen: Bool {
        hardware.inputVolumes[Self.headset].map { $0 > 0 } ?? (hardware.inputMutes[Self.headset] == false)
    }

    private func silence(_ silence: Silence) {
        hardware.inputVolumes[Self.headset] = silence == .ownButton ? nil : 0
        hardware.inputMutes[Self.headset] = silence == .levelAtZero ? nil : true
        hardware.report()
    }

    /// As its button does, or an app that uses it.
    private func open() {
        if hardware.inputVolumes[Self.headset] != nil { hardware.inputVolumes[Self.headset] = 0.6 }
        if hardware.inputMutes[Self.headset] != nil { hardware.inputMutes[Self.headset] = false }
        hardware.report()
    }

    @Test(arguments: Silence.allCases) func oneThatIsOpenedLaterIsMutedAgain(silence: Silence) {
        self.silence(silence)
        sound.monitor.toggleMicMute()
        for _ in 0..<5 {
            open()
            #expect(!isHeadsetOpen && microphone.warning == nil && microphone.isEverythingSilent)
        }
    }

    /// Afterwards it is as silent as it was, and the others are back.
    @Test(arguments: Silence.allCases, [true, false]) func itIsLeftSilentAfterwards(silence: Silence, isOpened: Bool) {
        self.silence(silence)
        sound.monitor.toggleMicMute()
        if isOpened { open() }
        let writes = hardware.inputWrites
        sound.monitor.toggleMicMute()
        #expect(!isHeadsetOpen && !microphone.isMicMuted)
        #expect(hardware.inputVolumes[10] == 0.7 && hardware.inputMutes[10] == false)
        // Two for the other one.
        #expect(hardware.inputWrites == writes + 2)
    }

    /// Unplugged, it is owed nothing: opened by its own button meanwhile, it stays open when it comes back.
    @Test func oneThatWasSilentBeforeIsNotSilencedWhenItReturns() {
        silence(.both)
        sound.monitor.toggleMicMute()
        hardware.inputs = [SampleSound.macMicrophone]
        hardware.report()
        sound.monitor.toggleMicMute()
        hardware.inputs = [SampleSound.macMicrophone, SampleSound.headsetMicrophone]
        open()
        #expect(isHeadsetOpen)
    }

    @Test func oneThatCannotBeMutedIsWarnedAbout() {
        silence(.both)
        hardware.refusingInputs = [Self.headset]
        sound.monitor.toggleMicMute()
        #expect(microphone.warning == nil && microphone.isEverythingSilent)
        open()
        #expect(microphone.warning == .notMuted(["AirPods Pro"]) && !microphone.isEverythingSilent)
        silence(.both)
        #expect(microphone.warning == nil && microphone.isEverythingSilent)
    }

    /// In a call its app may do so, with that option on. The others are back then, and what the app opened
    /// stays open: somebody has just pressed its button to speak.
    @Test(arguments: [true, false]) func aCallAppMayOpenIt(isAllowed: Bool) {
        silence(.both)
        microphone.allowsCallAppsToUnmute = isAllowed
        sound.monitor.toggleMicMute()
        hardware.recording = [Self.headset]
        open()
        #expect(microphone.isMicMuted != isAllowed && isHeadsetOpen == isAllowed)
        #expect(hardware.inputVolumes[10] == (isAllowed ? 0.7 : 0))
    }

    /// Gauge starts again with Mic Mute on, and the headset was opened meanwhile.
    @Test func itIsKnownAfterARelaunch() {
        silence(.both)
        sound.monitor.toggleMicMute()
        sound.monitor.stop()
        hardware.inputVolumes[Self.headset] = 0.6
        hardware.inputMutes[Self.headset] = false
        let relaunched = MicrophoneModel(hardware: hardware, defaults: sound.defaults)
        relaunched.retryWaits = []
        relaunched.start()
        #expect(relaunched.isMicMuted && !isHeadsetOpen)
        relaunched.toggleMicMute()
        #expect(!isHeadsetOpen && hardware.inputVolumes[10] == 0.7)
    }
}
