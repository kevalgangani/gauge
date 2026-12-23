import Foundation
import os

@testable import SwitcherFeature

/// Notes what the gate asks of the key watching.
final class FakeKeys: KeyWatching {
    struct State {
        var canStart = true
        /// Whether macOS lets it go on once it has started.
        var works = true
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
    func setWatching(_ isWatching: Bool) -> Bool {
        state.withLock { state in
            state.isWatching = isWatching && state.works
            return state.works || !isWatching
        }
    }
    func revive() -> Bool { state.withLock { $0.works || !$0.isWatching } }
    func use(_ table: ShortcutTable) { state.withLock { $0.table = table } }
    func setRecording(_ isRecording: Bool) { state.withLock { $0.isRecording = isRecording } }
    func close(session: Int) { state.withLock { $0.closed.append(session) } }
}

/// A gate with made-up keys and shortcuts, joined to settings as the engine does it.
@MainActor
final class MadeUpGate {
    let system = FakeSystemShortcuts()
    let keys = FakeKeys()
    let store = TestDefaults()
    let gate: SwitcherGate
    let settings: SwitcherSettings
    let recorder: ShortcutRecorder
    final class Counter {
        var beeps = 0
        var starts = 0
        var stops = 0
        var standsAside = 0
        /// How long each wait before another try was to be, and what ends the latest.
        var pauses: [Duration] = []
        var retry: CheckedContinuation<Void, any Error>?
    }
    let counter = Counter()

    init() {
        let keeper = SystemShortcutKeeper(shortcuts: system, defaults: store.defaults)
        let pause: (Duration) async throws -> Void = { [counter] duration in
            try await withCheckedThrowingContinuation { end in
                counter.pauses.append(duration)
                counter.retry = end
            }
        }
        gate = SwitcherGate(keys: keys, keeper: keeper, pause: pause) { Conditions() }
        settings = SwitcherSettings(defaults: store.defaults)
        recorder = ShortcutRecorder(settings: settings, gate: gate) { [counter] in counter.beeps += 1 }
        gate.onStart = { [counter] in counter.starts += 1 }
        gate.onStop = { [counter] in counter.stops += 1 }
        gate.onStandAside = { [counter] in counter.standsAside += 1 }
        settings.onChange = { [gate, settings] in Self.apply(settings, to: gate) }
    }

    static func apply(_ settings: SwitcherSettings, to gate: SwitcherGate) {
        gate.apply(
            isEnabled: settings.isEnabled,
            table: ShortcutTable(settings.activeShortcuts, backtickKeys: [50]),
            replacesSystemShortcuts: settings.replacesSystemSwitcher)
    }

    var isGaugesTurn: Bool { keys.state.withLock(\.isWatching) && system.off == [1, 2, 27, 220] }
    var isMacOSsTurn: Bool { !keys.state.withLock(\.isWatching) && system.off.isEmpty }
}
