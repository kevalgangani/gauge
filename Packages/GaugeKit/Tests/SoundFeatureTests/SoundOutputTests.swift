import CoreAudio
import Foundation
import GaugeCore
import GaugeTestSupport
import SystemKit
import Testing

@testable import SoundFeature

@MainActor
struct SoundOutputTests {
    private let speakers = device(1, "Speakers", transport: .builtIn)
    private let airPods = device(3, "AirPods", transport: .bluetooth)
    private let display = device(5, "LG UltraFine", transport: .displayPort)

    private func hardware() -> FakeSoundHardware {
        let hardware = FakeSoundHardware(outputs: [speakers, airPods], defaultID: 3)
        hardware.volumes = [1: 0.9, 3: 0.8]
        hardware.mutes = [1: false, 3: false]
        hardware.headphones = [3]
        return hardware
    }

    private func monitor(_ hardware: FakeSoundHardware, level: Double, name: String = #function) throws
        -> SoundMonitor
    {
        let defaults = try #require(UserDefaults(suiteName: "output-\(name)"))
        defaults.removePersistentDomain(forName: "output-\(name)")
        let preferences = SoundPreferences(defaults: defaults)
        preferences.lowersOnHeadphonesDisconnect = true
        preferences.disconnectVolume = level
        let monitor = SoundMonitor(
            hardware: hardware, preferences: preferences, settings: SettingsStore(), defaults: defaults)
        monitor.model.start()
        return monitor
    }

    private func unplugAndReplug(_ hardware: FakeSoundHardware, change: (() -> Void)? = nil) {
        hardware.outputs = [speakers]
        hardware.defaultID = 1
        hardware.report()
        change?()
        hardware.outputs = [speakers, airPods]
        hardware.defaultID = 3
        hardware.report()
    }

    /// The dropdown and a preview of it can be open at once: closing one keeps the other going.
    @Test func theAppListIsFollowedUntilTheLastViewCloses() throws {
        let store = TestDefaults()
        defer { store.cleanUp() }
        let apps = FakeAppAudio()
        let monitor = SoundMonitor(
            hardware: hardware(), appSystem: apps, preferences: SoundPreferences(defaults: store.defaults),
            settings: SettingsStore(defaults: store.defaults), defaults: store.defaults)
        monitor.detailDidOpen()
        monitor.detailDidOpen()
        monitor.detailDidClose()
        #expect(apps.isListening)
        monitor.detailDidClose()
        #expect(!apps.isListening)
        // A close without an open doesn't swallow the next open.
        monitor.detailDidClose()
        monitor.detailDidOpen()
        #expect(apps.isListening)
        monitor.detailDidClose()
    }

    @Test func aSilentVolumeAlsoMutesAndALouderOneUnmutes() {
        let hardware = hardware()
        let model = SoundModel(hardware: hardware)
        model.start()
        model.setVolume(0)
        #expect(hardware.mutes[3] == true)
        model.setVolume(0.3)
        #expect(hardware.mutes[3] == false)
    }

    @Test func theSpeakersGetTheirVolumeBackWhenHeadphonesReturn() throws {
        let hardware = hardware()
        let monitor = try monitor(hardware, level: 0.25)
        unplugAndReplug(hardware) { #expect(hardware.volumes[1] == 0.25) }
        #expect(hardware.volumes[1] == 0.9)
        #expect(monitor.model.lowered == nil)
    }

    @Test func aVolumeChangedMeanwhileIsKept() throws {
        let hardware = hardware()
        let monitor = try monitor(hardware, level: 0.25)
        unplugAndReplug(hardware) {
            #expect(hardware.volumes[1] == 0.25)
            hardware.volumes[1] = 0.4
        }
        #expect(hardware.volumes[1] == 0.4)
        #expect(monitor.model.lowered == nil)
    }

    @Test func loweringToZeroMutesAndReturningUnmutes() throws {
        let hardware = hardware()
        let monitor = try monitor(hardware, level: 0)
        hardware.outputs = [speakers]
        hardware.defaultID = 1
        hardware.report()
        #expect(hardware.volumes[1] == 0, "volume")
        #expect(hardware.mutes[1] == true)
        hardware.outputs = [speakers, airPods]
        hardware.defaultID = 3
        hardware.report()
        #expect(hardware.mutes[1] == false)
        #expect(monitor.model.lowered == nil)
    }

    @Test func aDisplayWithoutVolumeControlUsesItsOwnSpeakers() {
        let hardware = FakeSoundHardware(outputs: [display], defaultID: 5)
        hardware.displayVolumes = ["uid-5": 0.3]
        let model = SoundModel(hardware: hardware)
        model.start()
        #expect(model.usesDisplaySpeakers)
        #expect(model.canSetVolume)
        #expect(model.volume == 0.3)
        model.setVolume(0.6)
        #expect(hardware.displayVolumes["uid-5"] == 0.6)
        #expect(model.volume == 0.6)
    }

    @Test func soundEffectsCanPlayThroughAnotherOutput() {
        let hardware = hardware()
        hardware.effectsID = 1
        let model = SoundModel(hardware: hardware)
        model.start()
        #expect(model.soundEffectsDevice == speakers)
        model.selectSoundEffects(airPods)
        #expect(hardware.effectsID == 3)
        #expect(model.soundEffectsDevice == airPods)
    }

    /// The shortcut reads the outputs itself when nothing shows them, and finds one that connected
    /// since the last read.
    @Test func nextSoundOutputStaysWhateverThePriorityList() async throws {
        let defaults = try #require(UserDefaults(suiteName: "output-nextSoundOutput"))
        defaults.removePersistentDomain(forName: "output-nextSoundOutput")
        let hardware = hardware()
        let monitor = SoundMonitor(
            hardware: hardware, preferences: SoundPreferences(defaults: defaults), settings: SettingsStore(),
            defaults: defaults)
        // The list knows the display, which is unplugged at the last read.
        hardware.outputs = [speakers, airPods, display]
        monitor.model.refresh()
        monitor.outputPriority.isEnabled = true
        #expect(monitor.outputPriority.entries.map(\.uid) == [airPods, speakers, display].map(\.uid))
        hardware.outputs = [speakers, airPods]
        monitor.model.refresh()
        try await Task.sleep(for: .seconds(DevicePriorityModel.switchDelay * 2))

        hardware.outputs = [speakers, airPods, display]
        monitor.selectNextOutput()
        #expect(hardware.defaultID == display.id)
        try await Task.sleep(for: .seconds(DevicePriorityModel.switchDelay * 2))
        #expect(hardware.defaultID == display.id)
    }
}
