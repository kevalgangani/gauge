import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import SoundFeature

/// Pins what the Microphone item in the menu bar says while Mic Mute is on. "Muted" is a promise, and only
/// made when every microphone keeps it.
@Suite @MainActor struct MicrophoneItemTests {
    private func reading(_ sound: SampleSound) throws -> MenuBarReading {
        try #require(sound.monitor.menuBarItems.first { $0.id == "sound.mic" }).reading()
    }

    @Test func itSaysMutedOnlyWhenEveryMicrophoneIsSilent() throws {
        let sound = SampleSound()
        #expect(try reading(sound).valueText == "On")
        sound.monitor.toggleMicMute()
        let muted = try reading(sound)
        #expect(muted.valueText == "Muted" && muted.symbolName == "mic.slash.fill")
        #expect(muted.symbolOverlay == nil && muted.spokenStatus == nil)
    }

    /// One keeps recording. The item can't say which, but that something is wrong.
    @Test func aMicrophoneThatStaysOpenShowsAWarning() throws {
        let sound = SampleSound { hardware, _ in hardware.refusingInputs = [13] }
        sound.monitor.toggleMicMute()
        let warned = try reading(sound)
        #expect(warned.valueText == "Mic Mute On" && warned.symbolName == "mic.slash.fill")
        #expect(warned.symbolOverlay?.symbolName == "exclamationmark.triangle.fill")
        #expect(warned.spokenStatus == "a microphone may still be open")
        // It gives in, and reports it.
        sound.hardware.refusingInputs = []
        sound.hardware.inputVolumes[13] = 0
        sound.hardware.inputMutes[13] = true
        sound.hardware.report()
        let muted = try reading(sound)
        #expect(muted.valueText == "Muted" && muted.symbolOverlay == nil)
    }

    /// An iPhone's microphone has no controls, and nothing records from it. That is nothing to warn about,
    /// and nothing to promise either.
    @Test func anIdleMicrophoneWithoutControlsIsNoWarning() throws {
        let sound = SampleSound { hardware, _ in hardware.inputs.append(SampleSound.input(14, "iPhone", .other)) }
        sound.monitor.toggleMicMute()
        let reading = try reading(sound)
        #expect(reading.valueText == "Mic Mute On" && reading.symbolOverlay == nil && reading.spokenStatus == nil)
    }

    /// Another app opens a microphone that was silent, and its driver won't take it back: the warning comes,
    /// in the menu bar and in the dropdown.
    @Test func aMicrophoneThatIsOpenedAgainIsWarnedAbout() throws {
        let sound = SampleSound()
        sound.monitor.toggleMicMute()
        #expect(sound.monitor.microphone.warning == nil)
        sound.hardware.refusingInputs = [13]
        sound.hardware.inputVolumes[13] = 0.8
        sound.hardware.report()
        #expect(sound.monitor.microphone.warning == .notMuted(["AirPods Pro"]))
        #expect(try reading(sound).symbolOverlay != nil)
        // Closed again, all is well.
        sound.hardware.inputVolumes[13] = 0
        sound.hardware.report()
        #expect(sound.monitor.microphone.warning == nil)
        #expect(try reading(sound).valueText == "Muted")
    }
}
