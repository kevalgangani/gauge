import AppKit
import Testing
import os

@testable import SwitcherFeature

/// Notes what the gate asks of the key watching.
final class FakeKeys: KeyWatching {
    struct State {
        var canStart = true
        var isStarted = false
        var isWatching = false
        var isRecording = false
        var starts = 0
        var table = ShortcutTable([:])
        var closed: [Int] = []
    }
    let state = OSAllocatedUnfairLock(initialState: State())

    func start() -> Bool {
        state.withLock { state in
            if state.canStart, !state.isStarted { state.starts += 1 }
            state.isStarted = state.canStart
            return state.canStart
        }
    }
    func stop() {
        state.withLock {
            $0.isStarted = false
            $0.isWatching = false
        }
    }
    func setWatching(_ isWatching: Bool) { state.withLock { $0.isWatching = isWatching } }
    func revive() -> Bool { state.withLock(\.isWatching) }
    func use(_ table: ShortcutTable) { state.withLock { $0.table = table } }
    func setRecording(_ isRecording: Bool) { state.withLock { $0.isRecording = isRecording } }
    func close(session: Int) { state.withLock { $0.closed.append(session) } }
}

/// Who has the keys, Gauge or macOS, and the recording of new ones.
@MainActor
struct SwitcherGateTests {
    private let system = FakeSystemShortcuts()
    private let keys = FakeKeys()
    private let store = TestDefaults()
    private let gate: SwitcherGate
    private let settings: SwitcherSettings
    private let recorder: ShortcutRecorder
    private final class Counter {
        var beeps = 0
        var starts = 0
        var stops = 0
        var standsAside = 0
    }
    private let counter = Counter()

    init() {
        let keeper = SystemShortcutKeeper(shortcuts: system, defaults: store.defaults)
        gate = SwitcherGate(keys: keys, keeper: keeper) { Conditions() }
        settings = SwitcherSettings(defaults: store.defaults)
        recorder = ShortcutRecorder(settings: settings, gate: gate) { [counter] in counter.beeps += 1 }
        gate.onStart = { [counter] in counter.starts += 1 }
        gate.onStop = { [counter] in counter.stops += 1 }
        gate.onStandAside = { [counter] in counter.standsAside += 1 }
        settings.onChange = { [gate, settings] in Self.apply(settings, to: gate) }
    }

    private static func apply(_ settings: SwitcherSettings, to gate: SwitcherGate) {
        gate.apply(
            isEnabled: settings.isEnabled,
            table: ShortcutTable(settings.activeShortcuts, backtickKeys: [50]),
            replacesSystemShortcuts: settings.replacesSystemSwitcher)
    }

    private var isGaugesTurn: Bool { keys.state.withLock(\.isWatching) && system.off == [1, 2, 27, 220] }
    private var isMacOSsTurn: Bool { !keys.state.withLock(\.isWatching) && system.off.isEmpty }

    // MARK: - Standing aside

    @Test func turningOnAndOff() {
        #expect(isMacOSsTurn && gate.reason == nil)
        settings.isEnabled = true
        #expect(isGaugesTurn && gate.reason == nil && counter.starts == 1)
        settings.isEnabled = false
        #expect(isMacOSsTurn && !keys.state.withLock(\.isStarted))
        #expect(gate.reason == nil && counter.stops == 1 && counter.standsAside == 1)
    }

    @Test func eachReasonGivesTheKeysToMacOSUntilItIsOver() {
        settings.isEnabled = true
        for (conditions, reason) in [
            (Conditions(isTrusted: false), StandingAside.needsAccessibility),
            (Conditions(hasSecureInput: true), .secureInput), (Conditions(covering: [7]), .game),
        ] {
            gate.conditionsChanged(to: conditions)
            #expect(isMacOSsTurn && gate.reason == reason)
            gate.conditionsChanged(to: Conditions())
            #expect(isGaugesTurn && gate.reason == nil)
        }
        #expect(counter.standsAside == 3)
    }

    @Test func theReasonIsAlwaysThePresentOne() {
        settings.isEnabled = true
        gate.conditionsChanged(to: Conditions(covering: [7]))
        #expect(gate.reason == .game)
        gate.conditionsChanged(to: Conditions(hasSecureInput: true, covering: [7]))
        #expect(gate.reason == .secureInput)
        gate.conditionsChanged(to: Conditions(isTrusted: false, hasSecureInput: true))
        #expect(gate.reason == .needsAccessibility)
        gate.conditionsChanged(to: Conditions(hasSecureInput: true))
        #expect(gate.reason == .secureInput && isMacOSsTurn)
        settings.isEnabled = false
        #expect(gate.reason == nil)
    }

    @Test func permissionComingBackStartsEverythingAnew() {
        settings.isEnabled = true
        gate.conditionsChanged(to: Conditions(isTrusted: false))
        #expect(!keys.state.withLock(\.isStarted) && counter.stops == 1)
        gate.conditionsChanged(to: Conditions())
        #expect(keys.state.withLock(\.starts) == 2 && counter.starts == 2)
        // A password field doesn't: apps are followed meanwhile, and nothing is registered anew.
        gate.conditionsChanged(to: Conditions(hasSecureInput: true))
        gate.conditionsChanged(to: Conditions())
        #expect(keys.state.withLock(\.starts) == 2 && counter.starts == 2 && counter.stops == 1)
    }

    @Test func turningOnWithoutPermissionWaitsForIt() {
        let gate = SwitcherGate(
            keys: keys, keeper: SystemShortcutKeeper(shortcuts: system, defaults: store.defaults)
        ) { Conditions(isTrusted: false) }
        settings.isEnabled = true
        Self.apply(settings, to: gate)
        #expect(gate.reason == .needsAccessibility)
        #expect(!gate.isWatching && !gate.startRecording())
        gate.conditionsChanged(to: Conditions())
        #expect(gate.isWatching)
    }

    @Test func keysThatCannotBeWatchedStayWithMacOS() {
        keys.state.withLock { $0.canStart = false }
        settings.isEnabled = true
        #expect(isMacOSsTurn && gate.reason == .needsAccessibility)
        keys.state.withLock { $0.canStart = true }
        gate.conditionsChanged(to: Conditions())
        #expect(isGaugesTurn)
    }

    @Test func withoutReplacingMacOSKeepsItsShortcuts() {
        settings.isEnabled = true
        settings.replacesSystemSwitcher = false
        #expect(keys.state.withLock(\.isWatching) && system.off.isEmpty)
        settings.replacesSystemSwitcher = true
        #expect(isGaugesTurn)
        settings.setShortcut(SwitcherShortcut(keyCode: 48, modifiers: .control), for: .apps)
        #expect(system.off == [27, 220])
    }

    @Test func endingHandsBackForGood() {
        settings.isEnabled = true
        gate.finish()
        #expect(isMacOSsTurn)
        gate.conditionsChanged(to: Conditions(hasSecureInput: true))
        gate.conditionsChanged(to: Conditions())
        #expect(system.off.isEmpty)
    }

    // MARK: - What counts as a game

    @Test func onlyWhatCoversADisplayFromAboveIsAGame() {
        func covering(_ frame: CGRect, level: Int, pid: pid_t = 1, opacity: Double = 1) -> Bool {
            let surface = Surface(id: 7, pid: pid, level: level, frame: frame, opacity: opacity, isOnScreen: true)
            let displays = [MadeUpDesktop.left, MadeUpDesktop.right]
            return !Conditions.covering([surface], front: 1, displays: displays).isEmpty
        }
        let whole = MadeUpDesktop.right
        #expect(covering(whole, level: 25) && covering(whole.insetBy(dx: -10, dy: -10), level: 1000))
        // An ordinary fullscreen app, something being dragged, a small overlay, an overlay one can
        // see through, and another app's.
        #expect(!covering(whole, level: 0) && !covering(whole, level: 500))
        #expect(!covering(CGRect(x: 1600, y: 0, width: 300, height: 100), level: 1000))
        #expect(!covering(whole, level: 25, opacity: 0.5) && !covering(whole, level: 25, pid: 2))
        #expect(Conditions(covering: [7]).reason { $0 == 7 } == nil)
        #expect(Conditions(covering: [7, 8]).reason { $0 == 7 } == .game)
    }

    // MARK: - Recording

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

struct ConditionsPollerTests {
    /// Only reads, so it can use this Mac's real conditions.
    @Test func itTellsOfTheConditionsOnceAndGoesOnLooking() async {
        let (rounds, round) = AsyncStream.makeStream(of: Void.self)
        let changes = OSAllocatedUnfairLock(initialState: [Conditions]())
        let poller = ConditionsPoller {
            round.yield()
        } onChange: { conditions in
            changes.withLock { $0.append(conditions) }
        }
        poller.start(front: nil)
        var iterator = rounds.makeAsyncIterator()
        for _ in 0..<2 { await iterator.next() }
        poller.frontChanged(to: getpid())
        await iterator.next()
        poller.stop()
        let seen = changes.withLock { $0 }
        #expect(seen.first?.isTrusted == AXIsProcessTrusted())
        // Unless something really changed in that half second, once.
        #expect(!seen.isEmpty && zip(seen, seen.dropFirst()).allSatisfy { $0 != $1 })
    }
}
