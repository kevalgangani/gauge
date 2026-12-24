import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Pins the dropdown's sections and its first one, the outputs, read as VoiceOver reads them from
/// the drawn view.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct SoundDropdownTests {
    private func outputs(_ sound: SampleSound) async throws -> [String] {
        Array(try await sound.spoken().prefix { $0 != "App volume" })
    }

    // MARK: Sections

    @Test func theSectionsAreThoseOf170() {
        #expect(SoundDropdown.sections.map(\.id) == ["outputs", "mixer", "input", "apps"])
        #expect(
            SoundDropdown.sections.dropLast().map { String(localized: $0.title) } == [
                "Output", "App volume", "Microphone",
            ])
        #expect(SoundDropdown.sections.allSatisfy { $0.isShownByDefault })
        #expect(SampleSound().customization?.colorWells.map(\.id) == ["sectionTitles"])
    }

    @Test func anOrderSavedBy170IsKept() async throws {
        let sound = SampleSound(saved: [
            "dropdown.sound.sections": ["input", "outputs", "mixer", "apps"], "dropdown.sound.hidden": ["mixer"],
        ])
        let all = try await sound.spoken()
        #expect(!all.contains("App volume"))
        let places = ["Microphone", "Output volume, 45%"].map { all.firstIndex(of: $0) ?? -1 }
        #expect(places[0] > 0 && places == places.sorted(), "\(all)")
    }

    @Test func theCommandAndTheTileAreTheDesigns() {
        let monitor = SampleSound().monitor
        #expect(monitor.menuItems.map(\.id) == ["soundSettings"])
        #expect(monitor.menuItems.map(\.symbolName) == ["speaker.wave.2"])
        #expect(SoundMonitor.tint == .pink)
    }

    /// Ruled: an item's name stays 1.7.0's, as it is also in alerts, menus and Combined.
    @Test func theItemsKeepTheirNames() {
        let titles = SampleSound().monitor.menuBarItems.map { String(localized: $0.title) }
        #expect(titles == ["Volume", "Microphone"])
    }

    // MARK: Outputs

    @Test func theVolumeComesFirstThenTheOutputs() async throws {
        #expect(
            try await outputs(SampleSound()) == [
                "Sound", "Mute", "Output volume, 45%", "AirPods Pro, Bluetooth", "MacBook Pro Speakers, Built-in",
                "Studio Display, Thunderbolt",
            ])
    }

    @Test func clickingAnOutputPlaysThroughIt() async throws {
        let sound = SampleSound()
        let view = HostedView(sound.dropdown)
        #expect(try await view.element("AirPods Pro")?.isSelected == true)
        let speakers = try #require(try await view.element("MacBook Pro Speakers"))
        #expect(!speakers.isSelected)
        speakers.press { sound.hardware.defaultID == 1 }
        #expect(sound.hardware.defaultID == 1)
        #expect(try await view.element("MacBook Pro Speakers")?.isSelected == true)
        #expect(try await view.element("Output volume")?.spokenValue == "60%")
    }

    @Test func theSliderSetsTheVolume() async throws {
        let sound = SampleSound()
        let view = HostedView(sound.dropdown)
        let slider = try #require(try await view.element("Output volume"))
        #expect(slider.role == NSAccessibility.Role.slider.rawValue)
        slider.increment()
        #expect((sound.hardware.volumes[3] ?? 0) > 0.45)
    }

    /// As far as in 1.7.0: a twentieth of the way. macOS's own slider moves twice that.
    @Test func voiceOverMovesTheSlidersInSmallSteps() async throws {
        let sound = SampleSound()
        let view = HostedView(sound.dropdown)
        try #require(try await view.element("Output volume")).increment()
        #expect(abs((sound.hardware.volumes[3] ?? 0) - 0.5) < 0.001)
        try #require(try await view.element("Input volume")).increment()
        #expect(abs((sound.hardware.inputVolumes[10] ?? 0) - 0.75) < 0.001)
        // Of 200%.
        try #require(try await view.element("Music volume")).increment()
        #expect(abs(sound.setting("com.apple.Music").volume - 0.45) < 0.001)
        try #require(try await view.element("Music volume")).decrement()
        #expect(abs(sound.setting("com.apple.Music").volume - 0.35) < 0.001)
        // The end of the way is the end.
        for _ in 0..<12 { try #require(try await view.element("Output volume")).increment() }
        #expect(sound.hardware.volumes[3] == 1)
    }

    /// The knob keeps its place, so unmuting shows what comes back.
    @Test func aMutedOutputSaysSo() async throws {
        let sound = SampleSound()
        let view = HostedView(sound.dropdown)
        try #require(try await view.element("Mute")).press { sound.hardware.mutes[3] == true }
        #expect(sound.hardware.mutes[3] == true)
        let all = try await view.spoken()
        #expect(all.contains("Unmute") && all.contains("Output volume, Muted"), "\(all)")
        #expect(sound.hardware.volumes[3] == 0.45)
        try #require(try await view.element("Unmute")).press { sound.hardware.mutes[3] == false }
        #expect(try await view.element("Output volume")?.spokenValue == "45%")
    }

    @Test func anOutputThatCannotBeMutedHasNoButtonForIt() async throws {
        let sound = SampleSound { hardware, _ in hardware.mutes[3] = nil }
        let view = HostedView(sound.dropdown)
        #expect(try await view.element("Mute")?.isEnabled == false)
        #expect(try await view.element("Output volume")?.isEnabled == true)
    }

    @Test func anOutputWithoutAVolumeSaysWhereItIsSet() async throws {
        let sound = SampleSound { hardware, _ in hardware.volumes[3] = nil }
        let all = try await outputs(sound)
        #expect(all[1] == "This device's volume is set on the device itself.")
        #expect(!all.contains("Mute") && !all.contains { $0.hasPrefix("Output volume") })
        #expect(all.contains("AirPods Pro, Bluetooth"))
    }

    @Test func withoutAnyOutputItSaysSo() async throws {
        let sound = SampleSound { hardware, _ in
            hardware.outputs = []
            hardware.defaultID = nil
        }
        #expect(try await outputs(sound) == ["Sound", "No output devices."])
    }

    /// AirPlay speakers and HDMI displays say how they connect, as two can have the same name.
    @Test func everyKindOfConnectionIsNamed() async throws {
        let sound = SampleSound { hardware, _ in
            hardware.outputs = [
                SampleSound.output(6, "Kitchen", .airPlay), SampleSound.output(7, "Kitchen", .hdmi),
                SampleSound.output(8, "Loopback", .virtual), SampleSound.output(9, "Desk", .other),
            ]
            hardware.defaultID = 6
            hardware.volumes[6] = 0.3
        }
        #expect(
            try await outputs(sound).suffix(4) == [
                "Kitchen, AirPlay", "Kitchen, HDMI", "Loopback, Virtual", "Desk",
            ])
    }

    @Test func anOutputThatGoesLeavesTheList() async throws {
        let sound = SampleSound()
        let view = HostedView(sound.dropdown)
        #expect(try await view.element("Studio Display") != nil)
        sound.hardware.outputs = [SampleSound.speakers]
        sound.hardware.defaultID = 1
        sound.hardware.report()
        #expect(
            try await view.spoken().prefix { $0 != "App volume" } == [
                "Sound", "Mute", "Output volume, 60%", "MacBook Pro Speakers, Built-in",
            ])
    }

    // MARK: Combined

    /// What Combined shows of Sound, and the value beside its name.
    private func combined(_ sound: SampleSound) async throws -> (value: String?, block: [String]) {
        final class Box { var value: String? }
        let box = Box()
        let summary = HostedView(
            sound.monitor.combinedSummary.onPreferenceChange(DropdownHeadlineKey.self) { value in
                MainActor.assumeIsolated { box.value = value }
            })
        let block = try await summary.spoken()
        return (box.value, block)
    }

    /// The first section, whose slider says the volume. Beside the name it would stand there twice.
    @Test func combinedShowsTheVolumeOnce() async throws {
        let sound = SampleSound()
        var shown = try await combined(sound)
        #expect(shown.block.contains("Output volume, 45%") && shown.block.contains("AirPods Pro, Bluetooth"))
        #expect(!shown.block.contains("App volume") && !shown.block.contains("Sound"))
        #expect(shown.value == nil)
        sound.monitor.model.toggleMute()
        shown = try await combined(sound)
        #expect(shown.value == nil && shown.block.contains("Output volume, Muted"))
    }

    /// Without the Output section nothing else says it, as in 1.7.0.
    @Test func withoutTheOutputSectionTheVolumeStandsBesideTheName() async throws {
        let sound = SampleSound(saved: [
            "dropdown.sound.sections": ["outputs", "mixer", "input", "apps"], "dropdown.sound.hidden": ["outputs"],
        ])
        var shown = try await combined(sound)
        #expect(shown.value == "45%" && shown.block.first == "App volume", "\(shown)")
        sound.monitor.model.toggleMute()
        shown = try await combined(sound)
        #expect(shown.value == "Muted")
    }

    /// Combined takes the first section only. With another one moved to the top the volume isn't in it.
    @Test func withAnotherSectionFirstTheVolumeStandsBesideTheNameToo() async throws {
        let sound = SampleSound(saved: ["dropdown.sound.sections": ["input", "outputs", "mixer", "apps"]])
        let shown = try await combined(sound)
        #expect(shown.value == "45%" && shown.block.first == "Microphone", "\(shown)")
        #expect(!shown.block.contains { $0.hasPrefix("Output volume") })
        // Its own dropdown has the section, and no extra row.
        #expect(try await !sound.spoken().contains("AirPods Pro, 45%"))
    }
}
