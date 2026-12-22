import Testing

@testable import SoundFeature

/// Pins that Mic Mute's warning follows the microphones as they come, go and are used.
extension MicrophoneModelTests {
    @Test func anInputWithNoControlsThatConnectsAndTakesOverIsWarnedAbout() throws {
        let hardware = hardware()
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.retryWaits = []
        model.start()
        model.toggleMicMute()
        #expect(model.warning == nil)
        hardware.inputs.append(webcam)
        hardware.defaultInputID = webcam.id
        hardware.report()
        #expect(model.warning == .notMuted(["Webcam"]))
        hardware.inputs.removeAll { $0 == webcam }
        hardware.defaultInputID = builtIn.id
        hardware.report()
        #expect(model.warning == nil)
    }

    @Test func anInputWithNoControlsIsWarnedAboutOnceItStartsRecording() throws {
        let hardware = hardware()
        hardware.inputs.append(webcam)
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.retryWaits = []
        model.start()
        model.toggleMicMute()
        #expect(model.warning == nil)
        hardware.recording = [webcam.id]
        hardware.report()
        #expect(model.warning == .notMuted(["Webcam"]))
    }

    @Test func aNewInputThatIgnoresMutingIsWarnedAbout() throws {
        let hardware = hardware()
        hardware.inputs = [builtIn]
        hardware.refusingInputs = [11]
        let model = MicrophoneModel(hardware: hardware, defaults: try defaults())
        model.retryWaits = []
        model.start()
        model.toggleMicMute()
        hardware.inputs = [builtIn, usb]
        hardware.report()
        #expect(model.warning == .notMuted(["USB Mic"]))
    }
}
