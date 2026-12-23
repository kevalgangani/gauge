import AppKit
import Testing

@testable import SwitcherFeature

/// The recording of new keys.
@MainActor
struct ShortcutRecorderTests {
    private let stage = MadeUpGate()
    private var system: FakeSystemShortcuts { stage.system }
    private var keys: FakeKeys { stage.keys }
    private var gate: SwitcherGate { stage.gate }
    private var settings: SwitcherSettings { stage.settings }
    private var recorder: ShortcutRecorder { stage.recorder }
    private var counter: MadeUpGate.Counter { stage.counter }
    private var isMacOSsTurn: Bool { stage.isMacOSsTurn }
    private var isGaugesTurn: Bool { stage.isGaugesTurn }

    private let control = SwitcherShortcut(keyCode: 48, modifiers: .control)

    @Test func recordingSavesAndEnds() {
        settings.isEnabled = true
        settings.setShortcut(control, for: .windows)
        #expect(system.off == [1, 2])
        recorder.begin(.apps, in: nil)
        // Even keys that macOS would act on can be pressed.
        #expect(recorder.slot == .apps && keys.state.withLock(\.isRecording) && system.off == [1, 2, 27, 220])
        recorder.record(SwitcherShortcut(keyCode: 5, modifiers: .option))
        #expect(recorder.slot == nil && !keys.state.withLock(\.isRecording) && system.off.isEmpty)
        #expect(settings.shortcut(.apps) == SwitcherShortcut(keyCode: 5, modifiers: .option))
        #expect(keys.state.withLock(\.table).shortcuts[.apps]?.keyCode == 5)
    }

    @Test func keysAnotherShortcutHasAreRefusedAndTheWaitGoesOn() {
        settings.isEnabled = true
        recorder.begin(.windows, in: nil)
        recorder.record(ShortcutSlot.apps.standard)
        #expect(recorder.conflict == ShortcutRecorder.Conflict(slot: .windows, owner: .apps))
        #expect(recorder.slot == .windows && counter.beeps == 1)
        #expect(settings.shortcut(.windows) == ShortcutSlot.windows.standard)
        recorder.refuse()
        #expect(recorder.slot == .windows && counter.beeps == 2)
        recorder.record(control)
        #expect(recorder.slot == nil && recorder.conflict == nil && settings.shortcut(.windows) == control)
        // Nor does the message outlive the wait.
        recorder.begin(.windows, in: nil)
        recorder.record(ShortcutSlot.apps.standard)
        recorder.end()
        #expect(recorder.slot == nil && recorder.conflict == nil)
        // The keys it already has are no conflict.
        recorder.begin(.windows, in: nil)
        recorder.record(control)
        #expect(recorder.slot == nil && recorder.conflict == nil)
    }

    @Test func recordingEndsWhenAnythingElseNeedsTheKeys() {
        settings.isEnabled = true
        for conditions in [Conditions(hasSecureInput: true), Conditions(isTrusted: false)] {
            recorder.begin(.apps, in: nil)
            #expect(recorder.slot == .apps)
            gate.conditionsChanged(to: conditions)
            #expect(recorder.slot == nil && !keys.state.withLock(\.isRecording) && isMacOSsTurn)
            recorder.record(control)
            gate.conditionsChanged(to: Conditions())
            #expect(isGaugesTurn && settings.shortcut(.apps) == ShortcutSlot.apps.standard)
        }
        recorder.begin(.apps, in: nil)
        settings.isEnabled = false
        #expect(recorder.slot == nil && isMacOSsTurn)
    }

    @Test func recordingEndsWithTheWindowsFocus() {
        settings.isEnabled = true
        for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification] {
            let window = NSWindow()
            recorder.begin(.apps, in: window)
            NotificationCenter.default.post(name: name, object: NSWindow())
            #expect(recorder.slot == .apps)
            NotificationCenter.default.post(name: name, object: window)
            #expect(recorder.slot == nil && !keys.state.withLock(\.isRecording))
        }
    }

    @Test func recordingCannotBeginWhileKeysCannotBeWatched() {
        recorder.begin(.apps, in: nil)
        #expect(recorder.slot == nil && counter.beeps == 1 && !recorder.isAvailable)
        settings.isEnabled = true
        gate.conditionsChanged(to: Conditions(hasSecureInput: true))
        recorder.begin(.apps, in: nil)
        #expect(recorder.slot == nil && counter.beeps == 2 && isMacOSsTurn)
    }
}
