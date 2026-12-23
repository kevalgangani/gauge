import CoreGraphics
import Testing

@testable import SwitcherFeature

/// Who has the keys, Gauge or macOS.
@MainActor
struct SwitcherGateTests {
    private let stage = MadeUpGate()
    private var system: FakeSystemShortcuts { stage.system }
    private var keys: FakeKeys { stage.keys }
    private var gate: SwitcherGate { stage.gate }
    private var settings: SwitcherSettings { stage.settings }
    private var counter: MadeUpGate.Counter { stage.counter }
    private var isMacOSsTurn: Bool { stage.isMacOSsTurn }
    private var isGaugesTurn: Bool { stage.isGaugesTurn }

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
            keys: keys, keeper: SystemShortcutKeeper(shortcuts: system, defaults: stage.store.defaults)
        ) { Conditions(isTrusted: false) }
        settings.isEnabled = true
        MadeUpGate.apply(settings, to: gate)
        #expect(gate.reason == .needsAccessibility)
        #expect(!gate.isWatching && !gate.startRecording())
        gate.conditionsChanged(to: Conditions())
        #expect(gate.isWatching)
    }

    /// Ends the wait for another try.
    private func passPause() async {
        while counter.retry == nil { await Task.yield() }
        counter.retry?.resume()
        counter.retry = nil
        for _ in 0..<20 { await Task.yield() }
    }

    /// Nothing about the conditions tells that it would work now, so it is tried again and again.
    @Test func keysThatCannotBeWatchedStayWithMacOSUntilTheyCan() async {
        keys.state.withLock { $0.canStart = false }
        settings.isEnabled = true
        #expect(isMacOSsTurn && gate.reason == .keysRefused && counter.starts == 0)
        for _ in 0..<6 { await passPause() }
        #expect(isMacOSsTurn && counter.starts == 0)
        keys.state.withLock { $0.canStart = true }
        await passPause()
        #expect(isGaugesTurn && gate.reason == nil && counter.starts == 1)
        #expect(counter.pauses == [1, 2, 4, 8, 16, 30, 30].map { .seconds($0) })
    }

    /// As when Gauge is removed from the list in System Settings while the permission goes on
    /// reading as granted.
    @Test func whenTheWatchingDiesMacOSHasItsShortcutsBack() async {
        settings.isEnabled = true
        keys.state.withLock { $0.works = false }
        #expect(!keys.revive())
        gate.conditionsChanged(to: Conditions(canWatchKeys: false))
        #expect(isMacOSsTurn && gate.reason == .keysRefused && !gate.isWatching)
        #expect(!keys.state.withLock(\.isStarted) && counter.stops == 1 && counter.standsAside == 1)
        // With nothing being watched, there is nothing to report. That isn't taken for good news.
        #expect(keys.revive())
        gate.conditionsChanged(to: Conditions())
        settings.showsHints = false
        #expect(isMacOSsTurn && gate.reason == .keysRefused && counter.starts == 1)
        // Registered but not started, it never gets macOS's shortcuts, nor are apps followed.
        await passPause()
        #expect(isMacOSsTurn && gate.reason == .keysRefused && system.off.isEmpty)
        #expect(!keys.state.withLock(\.isStarted) && counter.starts == 1)
        keys.state.withLock { $0.works = true }
        await passPause()
        #expect(isGaugesTurn && gate.reason == nil && counter.starts == 2)
        #expect(counter.pauses == [1, 2].map { .seconds($0) })
    }

    @Test func aPermissionGivenAnewIsTriedAtOnce() async {
        settings.isEnabled = true
        gate.conditionsChanged(to: Conditions(canWatchKeys: false))
        #expect(gate.reason == .keysRefused)
        gate.conditionsChanged(to: Conditions(isTrusted: false))
        #expect(gate.reason == .needsAccessibility && isMacOSsTurn)
        gate.conditionsChanged(to: Conditions())
        #expect(isGaugesTurn && gate.reason == nil)
        // So does turning the switcher off and on. The wait that was under way then does nothing.
        gate.conditionsChanged(to: Conditions(canWatchKeys: false))
        settings.isEnabled = false
        #expect(gate.reason == nil && isMacOSsTurn)
        await passPause()
        #expect(isMacOSsTurn)
        settings.isEnabled = true
        #expect(isGaugesTurn)
    }

    @Test func aPasswordFieldDoesNotHideThatKeysAreRefused() {
        keys.state.withLock { $0.canStart = false }
        settings.isEnabled = true
        gate.conditionsChanged(to: Conditions(hasSecureInput: true))
        #expect(gate.reason == .keysRefused && isMacOSsTurn)
    }

    // MARK: - What others change

    @Test func shortcutsSomethingElseTurnedOnAreTakenAgain() {
        settings.isEnabled = true
        system.state.withLock { $0.enabled[1] = true }
        #expect(!isGaugesTurn)
        gate.checkShortcuts()
        #expect(isGaugesTurn)
        // Not while macOS is meant to have them, nor when they aren't to be replaced.
        gate.conditionsChanged(to: Conditions(hasSecureInput: true))
        gate.checkShortcuts()
        #expect(isMacOSsTurn)
        gate.conditionsChanged(to: Conditions())
        settings.replacesSystemSwitcher = false
        gate.checkShortcuts()
        #expect(system.off.isEmpty)
    }

    @Test func aVideoTakenForAGameIsNoneOnceItsAppHasDescribedIt() {
        final class Known { var windows: Set<CGWindowID> = [] }
        let known = Known()
        gate.isOrdinary = { known.windows.contains($0) }
        settings.isEnabled = true
        gate.conditionsChanged(to: Conditions(covering: [7]))
        gate.windowsChanged()
        #expect(isMacOSsTurn && gate.reason == .game)
        known.windows = [7]
        gate.windowsChanged()
        #expect(isGaugesTurn && gate.reason == nil)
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
}
