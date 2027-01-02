import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Pins that looking at Sound changes nothing: neither its page in Settings nor the preview there while
/// the module doesn't run. Everything that would act is saved here: a chosen microphone, Mic Mute, a
/// muted app and one sent elsewhere, both priority lists, and a lower volume without headphones.
@Suite(.showsNothing, .serialized) @MainActor struct SoundLookTests {
    private let sound: SampleSound

    init() throws {
        func list(_ entries: [(String, String)]) throws -> Data {
            try JSONEncoder().encode(entries.map { PriorityEntry(uid: $0.0, name: $0.1, isVirtual: false) })
        }
        let apps = [
            "com.apple.Music": AppAudioSetting(volume: 0.2, isMuted: true),
            "com.apple.Safari": AppAudioSetting(outputUID: "out-5"),
            // Quiet for now, so it needs nothing until it plays.
            "com.apple.podcasts": AppAudioSetting(volume: 0.5),
        ]
        sound = SampleSound(
            saved: [
                "sound.mic.preferred": "in-13", "sound.micMute.on": true,
                "sound.apps.settings": try JSONEncoder().encode(apps),
                "sound.priority.output.enabled": true,
                "sound.priority.output.list": try list([("out-5", "Old name"), ("out-1", "MacBook Pro Speakers")]),
                "sound.lowerOnHeadphonesDisconnect": true, "sound.finerVolumeSteps": true,
            ], isRunning: false)
    }

    /// Whether nothing was changed: no device, no app's audio, nothing saved.
    private func isUntouched(_ saved: NSDictionary) -> Bool {
        sound.hardware.writes == 0 && sound.apps.attempts == 0 && sound.volumeKeyChanges == 0 && self.saved == saved
    }

    private var saved: NSDictionary { sound.defaults.dictionaryRepresentation() as NSDictionary }

    @Test func openingOptionsOnlyReads() async throws {
        let before = saved
        let page = HostedView(
            Form { sound.monitor.settingsSections(in: .options) }.formStyle(.grouped).frame(height: 900), width: 620)
        let texts = try await page.elements().flatMap { [$0.label, $0.text] }
        // It says what is connected and what is in use.
        #expect(texts.contains("Old name") && texts.contains("MacBook Pro Speakers"), "\(texts)")
        #expect(!texts.contains("Not connected"))
        #expect(isUntouched(before))
        _ = HostedView(Form { sound.monitor.settingsRows(in: .dropdownContents) })
        _ = HostedView(Form { sound.monitor.settingsRows(in: .shortcut(id: "sound.nextOutput")) })
        // Long enough for a switch by priority.
        try await Task.sleep(for: .milliseconds(500))
        #expect(isUntouched(before))
    }

    private func open() {
        sound.monitor.setReadOnly(true)
        sound.monitor.start(sampler: Sampler(interval: .seconds(60)))
        sound.monitor.detailDidOpen()
    }

    private func close() {
        sound.monitor.detailDidClose()
        sound.monitor.stop()
        sound.monitor.setReadOnly(false)
    }

    @Test func thePreviewOnlyReads() async throws {
        let before = saved
        open()
        let view = HostedView(sound.dropdown)
        let shown = try await view.spoken()
        #expect(shown.contains("AirPods Pro, Bluetooth") && shown.contains { $0.hasPrefix("Music") }, "\(shown)")

        // It follows what changes meanwhile, such as headphones that go, and still only reads.
        sound.hardware.outputs = [SampleSound.speakers, SampleSound.display]
        sound.hardware.defaultID = 1
        sound.hardware.report()
        sound.apps.add(24, app: "com.apple.TV", name: "TV")
        sound.apps.report()
        try await Task.sleep(for: .milliseconds(500))
        let later = try await view.spoken()
        #expect(later.contains("Output volume, 60%") && later.contains { $0.hasPrefix("TV") }, "\(later)")
        #expect(isUntouched(before))

        close()
        sound.hardware.report()
        sound.apps.report()
        try await Task.sleep(for: .milliseconds(500))
        #expect(isUntouched(before))
        #expect(!sound.apps.isListening)
    }

    /// While monitoring is paused the preview's module waits to be started. Its page is opened meanwhile, and
    /// must leave it as it was told to be: only looking.
    @Test func openingThePageLeavesALookALook() async throws {
        let before = saved
        sound.monitor.setReadOnly(true)
        _ = try await HostedView(form: sound.monitor.settingsSections(in: .options)).elements()
        sound.monitor.start(sampler: Sampler(interval: .seconds(60)))
        sound.monitor.detailDidOpen()
        #expect(isUntouched(before))
        close()
    }

    /// What is saved applies as soon as the module is needed.
    private func expectItActs() async {
        #expect(sound.hardware.defaultInputID == 13)
        #expect(sound.hardware.inputVolumes == [10: 0, 13: 0])
        #expect(await waitUntil { self.sound.apps.live.count == 2 })
    }

    @Test func startedForRealAfterALookItActs() async {
        open()
        close()
        sound.monitor.start(sampler: Sampler(interval: .seconds(60)))
        sound.monitor.detailDidOpen()
        await expectItActs()
    }

    /// An item is added while its preview is open.
    @Test func neededForRealWhileLookedAtItActsAtOnce() async {
        open()
        sound.monitor.setReadOnly(false)
        await expectItActs()
    }

    /// The Mic Mute shortcut works from anywhere, also while its page is open.
    @Test func whatSomebodyDoesOnPurposeStillHappens() throws {
        sound.monitor.setReadOnly(true)
        sound.monitor.start(sampler: Sampler(interval: .seconds(60)))
        sound.monitor.toggleMicMute()
        sound.monitor.toggleMicMute()
        #expect(sound.hardware.inputVolumes == [10: 0, 13: 0])
        // An input that comes is muted too.
        sound.hardware.inputs.append(SampleSound.input(14, "Webcam", .usb))
        sound.hardware.inputVolumes[14] = 0.9
        sound.hardware.report()
        #expect(sound.hardware.inputVolumes[14] == 0)
    }

    /// The volumes of apps hold from launch, whether or not Sound is in the menu bar. A look must not
    /// stop that: an app that starts to play meanwhile gets its volume.
    @Test func aLookLeavesTheVolumesOfAppsInForce() async {
        sound.monitor.appAudio.startIfNeeded()
        #expect(sound.apps.live.count == 2)
        open()
        #expect(sound.apps.live.count == 2)
        sound.apps.add(23, app: "com.apple.podcasts", name: "Podcasts")
        sound.apps.report()
        #expect(await waitUntil { self.sound.apps.live.count == 3 })
        close()
        #expect(sound.apps.live.count == 3 && sound.apps.isListening)
    }
}
