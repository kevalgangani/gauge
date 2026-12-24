import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Pins that the dropdown says what is: no "Muted" beside a microphone that is open, nothing missing
/// before it was read, and the output's name and volume also when their section is hidden.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct SoundTruthTests {
    // MARK: Muted microphones

    /// A driver that takes the change and ignores it. The warning can't wait twelve seconds of retries.
    @Test func aMicrophoneThatStaysOpenIsNotCalledMuted() async throws {
        let sound = SampleSound { hardware, _ in hardware.refusingInputs = [10] }
        sound.monitor.microphone.retryWaits = MicrophoneModel.muteRetries
        sound.monitor.toggleMicMute()
        let view = HostedView(sound.dropdown)
        var all = try await view.spoken()
        #expect(all.contains("Mic Mute On") && all.contains("Input volume, 70%"), "\(all)")
        #expect(!all.contains("Input volume, Muted"))
        #expect(all.contains("Couldn't confirm that MacBook Pro Microphone went silent."))

        // It does what it was told at the next try.
        sound.hardware.refusingInputs = []
        #expect(await waitUntil { sound.hardware.inputVolumes[10] == 0 })
        sound.hardware.report()
        all = try await view.spoken()
        #expect(all.contains("Input volume, Muted"), "\(all)")
        #expect(!all.contains { $0.hasPrefix("Couldn't confirm") })
    }

    /// An input without a level that says it is muted.
    @Test func aMicrophoneWithOnlyASwitchIsSilentWhenItSaysSo() {
        let sound = SampleSound { hardware, _ in hardware.inputVolumes[10] = nil }
        #expect(!sound.monitor.microphone.isCurrentSilent)
        sound.monitor.toggleMicMute()
        #expect(sound.monitor.microphone.isCurrentSilent)
    }

    // MARK: Not read yet

    /// The preview of a module that is off: nobody has looked for devices.
    @Test func beforeTheDevicesWereReadNoneIsMissing() async throws {
        let sound = SampleSound(isRunning: false)
        let all = try await sound.spoken()
        #expect(all.contains("Microphone"))
        #expect(!all.contains("No input devices.") && !all.contains("No output devices."), "\(all)")
    }

    // MARK: Not readable

    /// The list of devices can't be read. So nobody knows that there are none, or which one is away.
    @Test func withoutAListOfDevicesNoneIsMissing() async throws {
        let sound = SampleSound(saved: [
            "sound.mic.preferred": "in-99",
            "sound.apps.settings": try JSONEncoder().encode(["com.apple.Music": AppAudioSetting(outputUID: "out-99")]),
        ])
        let isAway = { (all: [String]) in
            all.filter { $0.hasPrefix("Using the default until") || $0.contains("isn't connected") }.count
        }
        var all = try await sound.spoken(open: "com.apple.Music")
        #expect(isAway(all) == 2 && !all.contains("No data"), "\(all)")

        sound.hardware.listFails = true
        sound.hardware.report()
        all = try await sound.spoken(open: "com.apple.Music")
        #expect(all.filter { $0 == "No data" }.count == 2 && isAway(all) == 0, "\(all)")
        #expect(!all.contains("No output devices.") && !all.contains("No input devices."), "\(all)")

        // They are read again, and there are none.
        sound.hardware.listFails = false
        sound.hardware.outputs = []
        sound.hardware.inputs = []
        sound.hardware.report()
        all = try await sound.spoken()
        #expect(all.contains("No output devices.") && all.contains("No input devices."), "\(all)")
        #expect(!all.contains("No data"))
    }

    /// Nothing was plugged in or out by it either: the lists by priority keep what they know, and switch
    /// nothing when the devices can be read again.
    @Test func aListThatCannotBeReadDisconnectsNothing() async throws {
        let sound = SampleSound()
        for (list, picked) in [(sound.monitor.outputPriority, "out-1"), (sound.monitor.inputPriority, "in-10")] {
            list.isEnabled = true
            #expect(list.connected.contains(picked) && list.connected.count > 1)
        }
        let connected = [sound.monitor.outputPriority.connected, sound.monitor.inputPriority.connected]
        sound.hardware.listFails = true
        sound.hardware.report()
        #expect([sound.monitor.outputPriority.connected, sound.monitor.inputPriority.connected] == connected)
    }

    // MARK: The output when its section is hidden

    private func hidden(_ change: (FakeSoundHardware, FakeAppAudio) -> Void = { _, _ in }) -> SampleSound {
        SampleSound(
            saved: [
                "dropdown.sound.sections": ["outputs", "mixer", "input", "apps"], "dropdown.sound.hidden": ["outputs"],
            ], change: change)
    }

    /// As in the header of 1.7.0.
    @Test func withoutTheOutputSectionOneRowNamesTheOutputAndItsVolume() async throws {
        let sound = hidden()
        #expect(try await sound.spoken().prefix(3) == ["Sound", "AirPods Pro, 45%", "App volume"])
        sound.monitor.model.toggleMute()
        #expect(try await sound.spoken().prefix(3) == ["Sound", "AirPods Pro, Muted", "App volume"])
        // With the section there is no such row, and none in Combined, which has the value by the name.
        #expect(try await !SampleSound().spoken().contains("AirPods Pro, 45%"))
        let summary = HostedView(sound.monitor.combinedSummary)
        #expect(try await !summary.spoken().contains("AirPods Pro, Muted"))
    }

    @Test func anOutputWithoutAVolumeIsNamedToo() async throws {
        #expect(
            try await hidden { hardware, _ in hardware.volumes[3] = nil }.spoken().prefix(3)
                == ["Sound", "AirPods Pro", "App volume"])
        let nothing = hidden { hardware, _ in (hardware.outputs, hardware.defaultID) = ([], nil) }
        #expect(try await nothing.spoken().prefix(2) == ["Sound", "App volume"])
    }

    @Test func anOutputWithoutAVolumeCanStillBeMuted() async throws {
        let sound = SampleSound { hardware, _ in (hardware.volumes[3], hardware.mutes[3]) = (nil, true) }
        #expect(
            try await sound.spoken().prefix(3) == [
                "Sound", "This device's volume is set on the device itself.", "Muted",
            ])
    }

    // MARK: Two devices of one name

    @Test func aDevicesTagSaysItsNameAndHowItConnects() async throws {
        let tags = try await HostedView(SampleSound().dropdown).elements().map(\.help)
        for tag in ["AirPods Pro, Bluetooth", "MacBook Pro Speakers, Built-in", "Studio Display, Thunderbolt"] {
            #expect(tags.contains(tag), "\(tags)")
        }
    }

    /// Two "Kitchen"s: how each connects stands under it, in the list and under Play through.
    @Test func twoDevicesOfOneNameShowHowTheyConnect() async throws {
        func heights(_ second: String) async throws -> [CGFloat] {
            let sound = SampleSound { hardware, _ in
                hardware.outputs = [
                    SampleSound.output(6, "Kitchen", .airPlay), SampleSound.output(7, second, .hdmi),
                    SampleSound.output(1, "Speakers", .builtIn),
                ]
                (hardware.defaultID, hardware.volumes[6]) = (6, 0.3)
            }
            let selection = DisclosureSelection(openID: SoundAppRow.rowID("com.apple.Music"))
            let view = HostedView(sound.dropdown.environment(\.disclosureSelection, selection))
            let kinds = ["AirPlay", "HDMI", "Built-in"]
            let rows = try await view.elements().filter { row in
                row.isButton && kinds.contains { row.label.hasSuffix(", \($0)") }
            }
            return rows.map(\.frame.height)
        }
        let one = try await heights("Bedroom")
        let two = try await heights("Kitchen")
        #expect(one.count == 7 && two.count == 7, "\(one) \(two)")
        // The outputs, the outputs under Play through, and the Mac's microphone.
        for place in [0, 1, 3, 4] where two.count == 7 { #expect(two[place] > one[place], "\(place)") }
        for place in [2, 5, 6] where two.count == 7 { #expect(two[place] == one[place], "\(place)") }
    }

    // MARK: 1.7.0's colour

    @Test func theColourOfTheTitlesIsKept() throws {
        func colour(_ key: String) throws -> [NSColor?] {
            let sound = SampleSound(saved: [key: "#00FF00FF"]) { _, apps in apps.running = [] }
            let image = try #require(ViewRenderer.image(of: sound.dropdown, width: 320, isDark: false))
            return image.colors(columns: 0..<120).filter { color in
                guard let color, color.alphaComponent > 0.5 else { return false }
                return color.greenComponent > 0.8 && color.redComponent < 0.4 && color.blueComponent < 0.4
            }
        }
        #expect(try colour("dropdown.sound.color.sectionTitles").count > 50)
        #expect(try colour("dropdown.sound.color.titles").isEmpty)
    }
}
