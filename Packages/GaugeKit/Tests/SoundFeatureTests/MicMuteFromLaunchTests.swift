import Foundation
import GaugeCore
import Testing

@testable import SoundFeature

/// Mic Mute was on when Gauge was quit, or the Mac restarted. It holds from launch, though nothing of Sound
/// shows. In 1.7.0 it waited until something did.
@MainActor struct MicMuteFromLaunchTests {
    private static let shortcutKey = "KeyboardShortcuts_sound.micMute"

    /// What Gauge left: Mic Mute on, both microphones silent, and what they were before.
    private func afterRestart(_ others: [String: Any] = [:], isOn: Bool = true) throws -> SampleSound {
        let before = [
            "in-10": SavedInputState(wasMuted: false, volume: 0.7),
            "in-13": SavedInputState(wasMuted: false, volume: 0.5),
        ]
        var saved: [String: Any] = ["sound.micMute.on": isOn, "sound.mic.preferred": "in-13"]
        if isOn { saved["sound.micMute.saved"] = try JSONEncoder().encode(before) }
        return SampleSound(saved: saved.merging(others) { $1 }, isRunning: false) { hardware, _ in
            guard isOn else { return }
            hardware.inputVolumes = [10: 0, 13: 0]
            hardware.inputMutes = [10: true, 13: true]
        }
    }

    private func launch(_ sound: SampleSound) {
        sound.monitor.holdMicMute(settings: SettingsStore(defaults: sound.defaults), defaults: sound.defaults)
    }

    @Test func oneThatWasOpenedMeanwhileIsMutedAgain() throws {
        let sound = try afterRestart()
        (sound.hardware.inputVolumes[13], sound.hardware.inputMutes[13]) = (0.4, false)
        launch(sound)
        #expect(sound.hardware.inputVolumes == [10: 0, 13: 0] && sound.hardware.inputMutes[13] == true)
        // The chosen microphone is only used once Sound is needed.
        #expect(sound.hardware.defaultInputID == 10)
        #expect(sound.monitor.microphone.isEverythingSilent && sound.notices.isEmpty)
    }

    @Test func onesThatAreOpenedOrConnectLaterAreMuted() throws {
        let sound = try afterRestart()
        launch(sound)
        #expect(sound.hardware.inputWrites == 0)
        (sound.hardware.inputVolumes[10], sound.hardware.inputMutes[10]) = (0.4, false)
        sound.hardware.report(10)
        #expect(sound.hardware.inputVolumes[10] == 0)
        sound.hardware.inputs.append(SampleSound.input(14, "Webcam", .usb))
        (sound.hardware.inputVolumes[14], sound.hardware.inputMutes[14]) = (0.9, false)
        sound.hardware.report()
        #expect(sound.hardware.inputVolumes == [10: 0, 13: 0, 14: 0])

        // The shortcut ends it, and every level is back.
        sound.monitor.toggleMicMute()
        #expect(sound.hardware.inputVolumes == [10: 0.7, 13: 0.5, 14: 0.9])
        #expect(sound.hardware.inputMutes == [10: false, 13: false, 14: false])
    }

    /// Mic Mute went off while the headset was away, and then Gauge was quit.
    @Test func aHeadsetThatIsOwedItsLevelGetsIt() throws {
        let owed = ["in-13": SavedInputState(wasMuted: false, volume: 0.5)]
        let sound = try afterRestart(["sound.micMute.owed": try JSONEncoder().encode(owed)], isOn: false)
        sound.hardware.inputs = [SampleSound.macMicrophone]
        launch(sound)
        #expect(sound.hardware.inputWrites == 0)
        (sound.hardware.inputVolumes[13], sound.hardware.inputMutes[13]) = (0, true)
        sound.hardware.inputs.append(SampleSound.headsetMicrophone)
        sound.hardware.report()
        #expect(sound.hardware.inputVolumes == [10: 0.7, 13: 0.5] && sound.hardware.inputMutes[13] == false)
        #expect(sound.hardware.watched.isEmpty)
    }

    /// With the module off and no shortcut nobody could see it or end it, so it waits, as in 1.7.0. A
    /// shortcut that was taken away again is none.
    @Test(
        arguments: [
            (isModuleOn: true, shortcut: nil, holds: true), (isModuleOn: false, shortcut: nil, holds: false),
            (isModuleOn: false, shortcut: #"{"carbonKeyCode":46,"carbonModifiers":6144}"#, holds: true),
            (isModuleOn: false, shortcut: "", holds: false),
        ] as [(isModuleOn: Bool, shortcut: String?, holds: Bool)])
    func itHoldsWhereSomebodyCanEndIt(isModuleOn: Bool, shortcut: String?, holds: Bool) throws {
        let sound = try afterRestart()
        SettingsStore(defaults: sound.defaults).setModuleEnabled(isModuleOn, sound.monitor.featureID)
        if let shortcut { sound.defaults.set(shortcut.isEmpty ? false : shortcut, forKey: Self.shortcutKey) }
        (sound.hardware.inputVolumes[13], sound.hardware.inputMutes[13]) = (0.4, false)
        launch(sound)
        #expect((sound.hardware.writes > 0) == holds && (sound.hardware.inputVolumes[13] == 0) == holds)
        #expect(sound.hardware.watched.isEmpty != holds)
    }

    @Test func withoutMicMuteNothingIsReadOrWritten() throws {
        let sound = try afterRestart(isOn: false)
        launch(sound)
        #expect(sound.hardware.writes == 0 && sound.hardware.watched.isEmpty)
        #expect(!sound.monitor.microphone.isEverythingSilent)
    }

    /// The app's tests run in a copy of Gauge, and these make the real module too: both keep off this Mac's
    /// microphones.
    @Test func noTestRunIsGauge() {
        let gauge = URL(filePath: "/Applications/Gauge.app")
        #expect(SoundMonitor.isGauge(gauge, environment: [:]))
        #expect(
            !SoundMonitor.isGauge(gauge, environment: ["XCTestConfigurationFilePath": "/tmp/tests.xctestconfiguration"])
        )
        #expect(!SoundMonitor.isGauge(Bundle.main.bundleURL, environment: ProcessInfo.processInfo.environment))
        #expect(!SoundMonitor.isGauge(Bundle.main.bundleURL, environment: [:]), "\(Bundle.main.bundleURL)")
    }
}
