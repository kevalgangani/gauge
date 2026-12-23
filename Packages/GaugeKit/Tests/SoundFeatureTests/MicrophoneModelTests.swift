import CoreAudio
import Foundation
import GaugeCore
import SystemKit
import Testing

@testable import SoundFeature

/// Pins Mic Mute and the preferred microphone.
@MainActor
struct MicrophoneModelTests {
    let builtIn = AudioDevice(
        id: 10, uid: "mic-10", name: "MacBook Pro Microphone", transport: .builtIn, hasOutput: false, hasInput: true)
    let usb = AudioDevice(
        id: 11, uid: "mic-11", name: "USB Mic", transport: .usb, hasOutput: false, hasInput: true)
    let webcam = AudioDevice(
        id: 12, uid: "mic-12", name: "Webcam", transport: .usb, hasOutput: false, hasInput: true)

    func hardware() -> FakeSoundHardware {
        let hardware = FakeSoundHardware(outputs: [], defaultID: nil)
        hardware.inputs = [builtIn, usb]
        hardware.defaultInputID = 10
        hardware.inputMutes = [10: false]
        hardware.inputVolumes = [10: 0.7, 11: 0.6]
        return hardware
    }

    func defaults(_ name: String = #function) throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: "mic-\(name)"))
        defaults.removePersistentDomain(forName: "mic-\(name)")
        return defaults
    }

    @Test func readsTheCurrentInput() throws {
        let model = MicrophoneModel(hardware: hardware(), defaults: try defaults())
        model.start()
        #expect(model.current == builtIn)
        #expect(model.volume == 0.7)
        #expect(!model.isMicMuted)
    }

    @Test func micMuteMutesAndZeroesEachInputThenRestoresBoth() throws {
        let hardware = hardware()
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        #expect(model.isMicMuted)
        #expect(hardware.inputMutes[10] == true)
        #expect(hardware.inputVolumes[10] == 0)
        #expect(hardware.inputVolumes[11] == 0)
        #expect(model.warning == nil)
        model.toggleMicMute()
        #expect(!model.isMicMuted)
        #expect(hardware.inputMutes[10] == false)
        #expect(hardware.inputVolumes[10] == 0.7)
        #expect(hardware.inputVolumes[11] == 0.6)
    }

    @Test func anInputTheUserSilencedIsLeftAlone() throws {
        let hardware = hardware()
        hardware.inputMutes[10] = true
        hardware.inputVolumes[10] = 0
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        model.toggleMicMute()
        #expect(hardware.inputMutes[10] == true)
        #expect(hardware.inputVolumes[10] == 0)
    }

    @Test func anInputWithNoControlsIsRetriedBeforeAnyWarning() throws {
        let hardware = hardware()
        hardware.inputs.append(webcam)
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        #expect(model.isMicMuted)
        #expect(model.warning == nil)
    }

    @Test func anIdleInputWithNoControlsIsNotWarnedAbout() throws {
        let hardware = hardware()
        hardware.inputs.append(webcam)
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        model.verifyMute(attempt: MicrophoneModel.muteRetries.count)
        #expect(model.warning == nil)
    }

    @Test func anInputWithNoControlsIsWarnedAboutWhileItRecords() throws {
        let hardware = hardware()
        hardware.inputs.append(webcam)
        hardware.recording = [12]
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        model.verifyMute(attempt: MicrophoneModel.muteRetries.count)
        #expect(model.warning == .notMuted(["Webcam"]))
    }

    @Test func theDefaultInputWithNoControlsIsWarnedAbout() throws {
        let hardware = hardware()
        hardware.inputs.append(webcam)
        hardware.defaultInputID = 12
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        model.verifyMute(attempt: MicrophoneModel.muteRetries.count)
        #expect(model.warning == .notMuted(["Webcam"]))
    }

    @Test func anInputThatIgnoresMutingIsNotMutedOnEveryChange() throws {
        let hardware = hardware()
        hardware.refusingInputs = [11]
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        for _ in 0..<MicrophoneModel.refusalLimit { hardware.report() }
        let writes = hardware.inputWrites
        for _ in 0..<20 { hardware.report() }
        #expect(hardware.inputWrites == writes)
        #expect(hardware.inputVolumes[10] == 0)
        model.verifyMute(attempt: MicrophoneModel.muteRetries.count)
        #expect(model.warning == .notMuted(["USB Mic"]))
    }

    @Test func anInputThatTakesTheMuteIsStillMutedAgainOnEveryChange() throws {
        let hardware = hardware()
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        for _ in 0..<(MicrophoneModel.refusalLimit + 2) {
            hardware.inputVolumes[11] = 0.4
            hardware.report()
            #expect(hardware.inputVolumes[11] == 0)
        }
    }

    @Test func anUnreadableInputListIsNotTakenAsMuted() throws {
        let hardware = hardware()
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        hardware.listFails = true
        model.verifyMute(attempt: MicrophoneModel.muteRetries.count)
        #expect(model.warning == .unreadable)
        hardware.listFails = false
        model.verifyMute(attempt: MicrophoneModel.muteRetries.count)
        #expect(model.warning == nil)
    }

    @Test func aLevelRaisedElsewhereIsPutBackToZero() throws {
        let hardware = hardware()
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        hardware.inputVolumes[11] = 0.4
        hardware.report()
        #expect(hardware.inputVolumes[11] == 0)
        model.toggleMicMute()
        #expect(hardware.inputVolumes[11] == 0.6)
    }

    @Test func anInputThatAppearsWhileOnIsMuted() throws {
        let hardware = hardware()
        hardware.inputs = [builtIn]
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        hardware.inputs = [builtIn, usb]
        hardware.report()
        #expect(hardware.inputVolumes[11] == 0)
        model.toggleMicMute()
        #expect(hardware.inputVolumes[11] == 0.6)
    }

    @Test func anInputUnpluggedWhileOnGetsItsLevelBackWhenItReturns() throws {
        let hardware = hardware()
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.toggleMicMute()
        hardware.inputs = [builtIn]
        model.toggleMicMute()
        #expect(hardware.inputVolumes[11] == 0)
        hardware.inputs = [builtIn, usb]
        hardware.report()
        #expect(hardware.inputVolumes[11] == 0.6)
    }

    @Test func micMuteSurvivesARelaunch() throws {
        let hardware = hardware()
        let defaults = try defaults()
        MicrophoneModel(hardware: hardware, defaults: defaults).toggleMicMute()
        let relaunched = MicrophoneModel(hardware: hardware, defaults: defaults)
        #expect(relaunched.isMicMuted)
        relaunched.toggleMicMute()
        #expect(hardware.inputMutes[10] == false)
        #expect(hardware.inputVolumes[10] == 0.7)
        #expect(hardware.inputVolumes[11] == 0.6)
    }

    @Test func micMuteRestoresWhatStillReadsWhenOneSavedEntryDoesNot() throws {
        let hardware = hardware()
        let defaults = try defaults()
        MicrophoneModel(hardware: hardware, defaults: defaults).toggleMicMute()
        // A later version saved an extra field and one entry this version can't read.
        let saved = #"{"mic-10":{"wasMuted":false,"volume":0.7,"extra":1},"mic-11":{"volume":"loud"}}"#
        defaults.set(Data(saved.utf8), forKey: MicMuteKey.saved)
        let relaunched = MicrophoneModel(hardware: hardware, defaults: defaults)
        relaunched.toggleMicMute()
        #expect(hardware.inputMutes[10] == false)
        #expect(hardware.inputVolumes[10] == 0.7)
        #expect(defaults.data(forKey: MicMuteKey.saved + ".unreadable") != nil)
    }

    @Test func aCallAppUnmutingTurnsMicMuteOffWhenAllowed() throws {
        let hardware = hardware()
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.allowsCallAppsToUnmute = true
        model.start()
        model.toggleMicMute()
        hardware.recording = [10]
        hardware.inputMutes[10] = false
        hardware.report()
        #expect(!model.isMicMuted)
        #expect(hardware.inputVolumes[11] == 0.6)
    }

    @Test func thePreferredMicrophoneIsSwitchedBackTo() throws {
        let hardware = hardware()
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.start()
        model.select(builtIn)
        hardware.defaultInputID = 11
        hardware.report()
        #expect(hardware.defaultInputID == 10)
        hardware.inputs = [usb]
        hardware.report()
        #expect(model.isPreferredMissing)
        model.select(nil)
        #expect(!model.isPreferredMissing)
    }

    @Test func theMicItemShowsTheState() throws {
        let model = MicrophoneModel(hardware: hardware(), defaults: try defaults())
        #expect(SoundMonitor.micReading(model).symbolName == "mic.fill")
        model.toggleMicMute()
        #expect(SoundMonitor.micReading(model).symbolName == "mic.slash.fill")
    }

    /// Picking a microphone reads the inputs again, and finds one that connected since the last read.
    @Test func aPickedMicrophoneStaysWhateverThePriorityList() async throws {
        let defaults = try defaults()
        let hardware = hardware()
        let monitor = SoundMonitor(
            hardware: hardware, preferences: SoundPreferences(defaults: defaults), settings: SettingsStore(),
            defaults: defaults)
        // The list knows the webcam, which is unplugged at the last read.
        hardware.inputs = [builtIn, usb, webcam]
        monitor.microphone.refresh()
        monitor.inputPriority.isEnabled = true
        #expect(monitor.inputPriority.entries.map(\.uid) == [builtIn, usb, webcam].map(\.uid))
        hardware.inputs = [builtIn, usb]
        monitor.microphone.refresh()
        try await Task.sleep(for: .seconds(DevicePriorityModel.switchDelay * 2))

        hardware.inputs = [builtIn, usb, webcam]
        monitor.microphone.select(usb)
        #expect(hardware.defaultInputID == usb.id)
        try await Task.sleep(for: .seconds(DevicePriorityModel.switchDelay * 2))
        #expect(hardware.defaultInputID == usb.id)
    }
}
