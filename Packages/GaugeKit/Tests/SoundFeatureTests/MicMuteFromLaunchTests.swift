import Foundation
import GaugeCore
import Testing

@testable import SoundFeature

/// Mic Mute was on when Gauge was quit, or the Mac restarted. It holds from launch, though nothing of Sound
/// shows. In 1.7.0 it waited until something did.
@MainActor struct MicMuteFromLaunchTests {
    /// How somebody could end Mic Mute after a launch.
    enum WayToEnd: CaseIterable { case module, shortcut, shortcutTakenAway, none }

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

    private let clock = ManualClock()

    private func launch(_ sound: SampleSound) {
        sound.goes(by: clock)
        sound.monitor.holdMicMute(settings: SettingsStore(defaults: sound.defaults), defaults: sound.defaults)
    }

    @Test func oneThatWasOpenedMeanwhileIsMutedAgain() throws {
        let sound = try afterRestart()
        (sound.hardware.inputVolumes[13], sound.hardware.inputMutes[13]) = (0.4, false)
        launch(sound)
        #expect(sound.hardware.inputVolumes == [10: 0, 13: 0] && sound.hardware.inputMutes[13] == true)
        // The chosen microphone is only used once Sound is needed.
        #expect(sound.hardware.defaultInputID == 10)
        #expect(sound.monitor.microphone.isEverythingSilent)
    }

    /// Who forgot that Mic Mute is on must learn why nobody hears them, and which keys end it. Once, and only
    /// if there was something to silence.
    @Test(arguments: [true, false]) func itSaysSoWhenItHadToSilenceSomething(isOpen: Bool) throws {
        let sound = try afterRestart()
        if isOpen { (sound.hardware.inputVolumes[13], sound.hardware.inputMutes[13]) = (0.4, false) }
        launch(sound)
        // Gauge knows its shortcuts only once it is up.
        #expect(sound.notices.isEmpty)
        sound.monitor.setShortcutTexts { $0 == "sound.micMute" ? "⌃⌥M" : nil }
        launch(sound)
        clock.advance(60)
        #expect(sound.notices == (isOpen ? [MicMuteNotice(state: .muted, shortcut: "⌃⌥M")] : []))
    }

    /// Turned off again in that moment, there is nothing to say but that.
    @Test func itSaysNothingOldAfterItWasTurnedOff() throws {
        let sound = try afterRestart()
        (sound.hardware.inputVolumes[13], sound.hardware.inputMutes[13]) = (0.4, false)
        launch(sound)
        sound.monitor.toggleMicMute()
        clock.advance(60)
        #expect(sound.notices.map(\.state) == [.off])
    }

    /// Nobody could end it at launch, so it waited. Now the module is turned on, or the shortcut set.
    @Test(arguments: [WayToEnd.module, .shortcut]) func itHoldsAsSoonAsSomebodyCanEndIt(way: WayToEnd) throws {
        let sound = try afterRestart()
        let settings = SettingsStore(defaults: sound.defaults)
        settings.setModuleEnabled(false, sound.monitor.featureID)
        (sound.hardware.inputVolumes[13], sound.hardware.inputMutes[13]) = (0.4, false)
        sound.goes(by: clock)
        let center = NotificationCenter()
        sound.monitor.keepHoldingMicMute(settings: settings, defaults: sound.defaults, center: center)
        center.post(name: UserDefaults.didChangeNotification, object: sound.defaults)
        #expect(sound.hardware.writes == 0)
        if way == .module {
            settings.setModuleEnabled(true, sound.monitor.featureID)
        } else {
            sound.defaults.set(#"{"carbonKeyCode":46,"carbonModifiers":6144}"#, forKey: Self.shortcutKey)
        }
        for _ in 0..<3 { center.post(name: UserDefaults.didChangeNotification, object: sound.defaults) }
        clock.advance(60)
        #expect(sound.hardware.inputVolumes == [10: 0, 13: 0] && sound.notices.count == 1)
        // Settings change all the time. While it holds, that costs nothing.
        let reads = sound.hardware.reads
        center.post(name: UserDefaults.didChangeNotification, object: sound.defaults)
        #expect(sound.hardware.reads == reads)
    }

    /// Owed since an old session, but somebody has set a level since. That one stays.
    @Test func aLevelOwedSinceLongAgoOpensNothing() throws {
        let owed = ["in-13": SavedInputState(wasMuted: false, volume: 0.9)]
        let sound = try afterRestart(["sound.micMute.owed": try JSONEncoder().encode(owed)], isOn: false)
        (sound.hardware.inputVolumes[13], sound.hardware.inputMutes[13]) = (0.2, false)
        launch(sound)
        #expect(sound.hardware.inputVolumes == [10: 0.7, 13: 0.2] && sound.hardware.inputWrites == 0)
        #expect(sound.monitor.microphone.owed.isEmpty && sound.hardware.watched.isEmpty)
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
    @Test(arguments: WayToEnd.allCases) func itHoldsWhereSomebodyCanEndIt(way: WayToEnd) throws {
        let sound = try afterRestart()
        SettingsStore(defaults: sound.defaults).setModuleEnabled(way == .module, sound.monitor.featureID)
        if way == .shortcut {
            sound.defaults.set(#"{"carbonKeyCode":46,"carbonModifiers":6144}"#, forKey: Self.shortcutKey)
        }
        if way == .shortcutTakenAway { sound.defaults.set(false, forKey: Self.shortcutKey) }
        let holds = way == .module || way == .shortcut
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
