import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Pins the microphones in the drawn dropdown, and every state 1.7.0 had there.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct SoundMicrophoneTests {
    private func microphone(_ sound: SampleSound) async throws -> [String] {
        let all = try await sound.spoken()
        return Array(all[try #require(all.firstIndex(of: "Microphone"), "\(all)")...])
    }

    @Test func theLevelComesFirstThenTheMicrophonesAndTheSwitch() async throws {
        #expect(
            try await microphone(SampleSound()) == [
                "Microphone", "Input volume, 70%", "MacBook Pro Microphone, Built-in", "AirPods Pro, Bluetooth",
                "Mute every microphone, 0",
            ])
    }

    @Test func theSliderSetsTheLevel() async throws {
        let sound = SampleSound()
        try #require(try await HostedView(sound.dropdown).element("Input volume")).increment()
        #expect((sound.hardware.inputVolumes[10] ?? 0) > 0.7)
    }

    @Test func theSwitchMutesEveryMicrophoneAndPutsThemBack() async throws {
        let sound = SampleSound()
        let view = HostedView(sound.dropdown)
        try #require(try await view.element("Mute every microphone")).press { sound.monitor.microphone.isMicMuted }
        #expect(sound.hardware.inputMutes == [10: true, 13: true] && sound.hardware.inputVolumes == [10: 0, 13: 0])
        var all = try await view.elements()
        #expect(all.contains { $0.spoken == "Mic Mute On" })
        #expect(all.contains { $0.label == "Input volume" && $0.spokenValue == "Muted" && !$0.isEnabled })
        #expect(all.contains { $0.spoken == "Mute every microphone, 1" })

        try #require(try await view.element("Mute every microphone")).press { !sound.monitor.microphone.isMicMuted }
        #expect(sound.hardware.inputMutes == [10: false, 13: false])
        #expect(sound.hardware.inputVolumes == [10: 0.7, 13: 0.5])
        all = try await view.elements()
        #expect(all.contains { $0.label == "Input volume" && $0.spokenValue == "70%" && $0.isEnabled })
    }

    @Test func clickingAMicrophoneRecordsFromItAndKeepsToIt() async throws {
        let sound = SampleSound()
        let view = HostedView(sound.dropdown)
        let rows = try await view.elements().filter { $0.label == "AirPods Pro, Bluetooth" }
        // The first is the output.
        try #require(rows.count == 2)
        #expect(!rows[1].isSelected)
        rows[1].press { sound.hardware.defaultInputID == 13 }
        #expect(sound.hardware.defaultInputID == 13)
        #expect(sound.defaults.string(forKey: "sound.mic.preferred") == "in-13")
        let note = "Gauge switches back to AirPods Pro whenever macOS changes the microphone."
        #expect(try await view.elements().contains { $0.text == note })
        try #require(try await view.element("Follow macOS")).press { sound.monitor.microphone.preferredUID == nil }
        #expect(sound.monitor.microphone.preferredUID == nil)
        #expect(try await !view.elements().contains { $0.text == note })
    }

    @Test func aChosenMicrophoneThatIsAwayIsMentioned() async throws {
        let sound = SampleSound(saved: ["sound.mic.preferred": "in-99"])
        let all = try await microphone(sound)
        #expect(all.contains("Using the default until your chosen microphone is back."))
        #expect(all.contains("Follow macOS"))
    }

    @Test func aMicrophoneWithoutALevelSaysWhereItIsSet() async throws {
        let sound = SampleSound { hardware, _ in hardware.inputVolumes[10] = nil }
        let all = try await microphone(sound)
        #expect(all.contains("This input's volume is set on the device itself."))
        #expect(!all.contains { $0.hasPrefix("Input volume") } && all.contains("Mute every microphone, 0"))
    }

    @Test func withoutAMicrophoneItSaysSo() async throws {
        let sound = SampleSound { hardware, _ in
            hardware.inputs = []
            hardware.defaultInputID = nil
        }
        #expect(try await microphone(sound) == ["Microphone", "No input devices.", "Mute every microphone, 0"])
    }

    @Test func whatMicMuteCannotConfirmIsAWarning() async throws {
        let webcam = SampleSound.input(14, "Webcam", .usb)
        let sound = SampleSound { hardware, _ in
            hardware.inputs.append(webcam)
            // An input with no controls that something records from: it can't be muted.
            hardware.recording = [14]
        }
        sound.monitor.toggleMicMute()
        #expect(try await microphone(sound).contains("Couldn't confirm that Webcam went silent."))
        sound.monitor.microphone.warning = .notRestored(["Webcam", "AirPods Pro"])
        #expect(
            try await microphone(sound).contains(
                """
                Couldn't confirm that the input volume of Webcam and AirPods Pro is back to what it was. \
                Check it here.
                """
            ))
        sound.monitor.microphone.warning = .unreadable
        #expect(
            try await microphone(sound).contains("Couldn't read the microphones to confirm they're muted."))
    }
}
