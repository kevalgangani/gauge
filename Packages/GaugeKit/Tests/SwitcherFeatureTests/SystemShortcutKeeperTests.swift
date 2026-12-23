import CoreGraphics
import Foundation
import Testing
import os

@testable import SwitcherFeature

/// macOS's shortcuts as the test wants them; the real ones are never touched.
final class FakeSystemShortcuts: SystemShortcuts {
    struct State {
        var enabled: [Int32: Bool] = [1: true, 2: true, 27: true, 220: true]
        var keys: [Int32: UInt64] = [
            1: 48 << 32 | CGEventFlags.maskCommand.rawValue,
            2: 48 << 32 | CGEventFlags([.maskCommand, .maskShift]).rawValue,
            27: 50 << 32 | CGEventFlags.maskCommand.rawValue,
            220: 50 << 32 | CGEventFlags([.maskCommand, .maskShift]).rawValue,
        ]
        /// Those macOS refuses to change.
        var stubborn: Set<Int32> = []
        var changes: [Int32] = []
        /// Called before each change with the shortcut's number and whether it is turned on.
        var before: (@Sendable (Int32, Bool) -> Void)?
    }

    let state = OSAllocatedUnfairLock(uncheckedState: State())

    func isEnabled(_ id: Int32) -> Bool? { state.withLock { $0.enabled[id] } }

    func keys(of id: Int32) -> (keyCode: UInt16, modifiers: UInt32)? {
        state.withLock { $0.keys[id] }.map { (UInt16($0 >> 32), UInt32(truncatingIfNeeded: $0)) }
    }

    func setKeys(_ keyCode: UInt64, _ flags: CGEventFlags, of id: Int32) {
        state.withLock { $0.keys[id] = keyCode << 32 | flags.rawValue }
    }

    func setEnabled(_ id: Int32, _ isEnabled: Bool) -> Bool {
        state.withLock(\.before)?(id, isEnabled)
        return state.withLock { state in
            state.changes.append(id)
            guard !state.stubborn.contains(id) else { return false }
            state.enabled[id] = isEnabled
            return true
        }
    }

    /// Those that are off now.
    var off: Set<Int32> { state.withLock { Set($0.enabled.filter { !$0.value }.keys) } }
}

struct SystemShortcutKeeperTests {
    private let system = FakeSystemShortcuts()
    private let store = TestDefaults()
    private var defaults: UserDefaults { store.defaults }
    private var record: Any? { defaults.object(forKey: "switcher.suppressedSystemShortcuts") }
    private let standard = ShortcutTable(
        [.apps: ShortcutSlot.apps.standard, .windows: ShortcutSlot.windows.standard], backtickKeys: [50])

    private func keeper() -> SystemShortcutKeeper { SystemShortcutKeeper(shortcuts: system, defaults: defaults) }

    // MARK: - Which clash

    @Test func thoseWithTheSameKeysClash() {
        #expect(keeper().clashes(with: standard) == [1, 2, 27, 220])
        #expect(keeper().clashes(with: ShortcutTable([.apps: ShortcutSlot.apps.standard])) == [1, 2])
        #expect(keeper().clashes(with: ShortcutTable([.windows: ShortcutSlot.windows.standard])) == [27, 220])
        #expect(keeper().clashes(with: ShortcutTable([.allWindows: ShortcutSlot.allWindows.standard])).isEmpty)
        #expect(keeper().clashes(with: ShortcutTable([:])).isEmpty)
    }

    @Test func aShortcutWithShiftClashesOnlyWithItself() {
        let table = ShortcutTable([.apps: SwitcherShortcut(keyCode: 48, modifiers: [.command, .shift])])
        #expect(keeper().clashes(with: table) == [2])
    }

    @Test func keysTheUserMovedClashOnlyWhereTheyAreNow() {
        system.setKeys(50, [.maskAlternate], of: 27)
        #expect(keeper().clashes(with: standard) == [1, 2, 220])
        system.setKeys(48, [.maskAlternate], of: 27)
        #expect(keeper().clashes(with: ShortcutTable([.allWindows: ShortcutSlot.allWindows.standard])) == [27])
        system.state.withLock { $0.keys[27] = nil }
        #expect(!keeper().clashes(with: standard).contains(27))
    }

    @Test func fnMakesAnotherShortcutExceptOnArrows() {
        system.setKeys(48, [.maskCommand, .maskSecondaryFn], of: 1)
        #expect(keeper().clashes(with: standard) == [2, 27, 220])
        system.setKeys(124, [.maskControl, .maskSecondaryFn, .maskNumericPad], of: 1)
        let arrow = ShortcutTable([.apps: SwitcherShortcut(keyCode: 124, modifiers: .control)])
        #expect(keeper().clashes(with: arrow) == [1])
    }

    // MARK: - Taking over and handing back

    @Test func creatingItChangesNothing() {
        defaults.set([1, 27], forKey: SystemShortcutKeeper.recordKey)
        _ = keeper()
        #expect(system.state.withLock(\.changes).isEmpty && record as? [Int] == [1, 27])
    }

    @Test func theRecordCoversEveryShortcutThatIsOff() {
        let keeper = keeper()
        keeper.takeOver(for: standard)
        #expect(system.off == [1, 2, 27, 220] && record as? [Int] == [1, 2, 27, 220])
        keeper.takeOver(for: ShortcutTable([.apps: ShortcutSlot.apps.standard]))
        #expect(system.off == [1, 2] && record as? [Int] == [1, 2])
        keeper.handBack()
        #expect(system.off.isEmpty && record == nil)
    }

    @Test func aShortcutIsOnRecordBeforeItGoesOffAndUntilItIsOn() {
        nonisolated(unsafe) let defaults = defaults
        let wrong = OSAllocatedUnfairLock(initialState: 0)
        system.state.withLock {
            $0.before = { id, _ in
                let record = defaults.array(forKey: "switcher.suppressedSystemShortcuts") as? [Int] ?? []
                if !record.contains(Int(id)) { wrong.withLock { $0 += 1 } }
            }
        }
        let keeper = keeper()
        keeper.takeOver(for: standard)
        keeper.handBack()
        #expect(wrong.withLock { $0 } == 0 && system.state.withLock(\.changes).count == 8)
    }

    @Test func oneTheUserTurnedOffIsLeftAlone() {
        system.state.withLock { $0.enabled[27] = false }
        let keeper = keeper()
        keeper.takeOver(for: standard)
        #expect(record as? [Int] == [1, 2, 220])
        keeper.handBack()
        #expect(system.off == [27])
        system.state.withLock { $0.enabled = [:] }
        keeper.takeOver(for: standard)
        #expect(record == nil)
    }

    @Test func takingOverAgainChangesNothing() {
        let keeper = keeper()
        keeper.takeOver(for: standard)
        let changes = system.state.withLock(\.changes)
        keeper.takeOver(for: standard)
        #expect(system.state.withLock(\.changes) == changes)
    }

    @Test func oneMacOSRefusesToTurnOffIsNotOnRecord() {
        let system = system
        system.state.withLock {
            $0.before = { id, isOn in
                system.state.withLock { $0.stubborn = id == 2 && !isOn ? [2] : [] }
            }
        }
        keeper().takeOver(for: standard)
        #expect(system.off == [1, 27, 220] && record as? [Int] == [1, 27, 220])
    }

    // MARK: - Others that change them

    @Test func whatOthersTurnOnIsTurnedOffAgainButNotForever() {
        let keeper = keeper()
        keeper.takeOver(for: standard)
        for _ in 0..<SystemShortcutKeeper.mostReturns {
            system.state.withLock { $0.enabled[1] = true }
            keeper.takeOver(for: standard)
            #expect(system.off == [1, 2, 27, 220] && record as? [Int] == [1, 2, 27, 220])
        }
        // Whoever insists has it, and it isn't Gauge's to turn on any more.
        system.state.withLock { $0.enabled[1] = true }
        let changes = system.state.withLock(\.changes).count
        for _ in 0..<3 { keeper.takeOver(for: standard) }
        #expect(system.off == [2, 27, 220] && record as? [Int] == [2, 27, 220])
        #expect(system.state.withLock(\.changes).count == changes)
        // Until Gauge has handed the keys back once.
        keeper.handBack()
        keeper.takeOver(for: standard)
        #expect(system.off == [1, 2, 27, 220])
    }

    /// It repairs the record both share as it starts, and hands everything back as it ends.
    @Test func aSecondCopyOfGaugeIsPutRight() {
        let first = keeper()
        first.takeOver(for: standard)
        let second = keeper()
        second.repair()
        #expect(system.off.isEmpty && record == nil)
        first.takeOver(for: standard)
        second.takeOver(for: standard)
        second.finish()
        #expect(system.off.isEmpty)
        first.takeOver(for: standard)
        #expect(system.off == [1, 2, 27, 220] && record as? [Int] == [1, 2, 27, 220])
        first.finish()
        #expect(system.off.isEmpty && record == nil)
    }

    /// Off when Gauge starts, because another switcher has it, and on once that one has quit.
    @Test func oneAnotherSwitcherHadIsTakenOnceItIsFree() {
        system.state.withLock { $0.enabled[1] = false }
        let keeper = keeper()
        keeper.takeOver(for: standard)
        #expect(record as? [Int] == [2, 27, 220])
        system.state.withLock { $0.enabled[1] = true }
        keeper.takeOver(for: standard)
        #expect(system.off == [1, 2, 27, 220] && Set(record as? [Int] ?? []) == [1, 2, 27, 220])
    }

    // MARK: - After a crash

    @Test func anEarlierRunsShortcutsAreTurnedOnAgain() {
        keeper().takeOver(for: standard)
        // That one crashed. The next one starts.
        let next = keeper()
        next.repair()
        #expect(system.off.isEmpty && record == nil)
    }

    @Test func oneMacOSRefusesToTurnOnStaysOnRecordForTheNextTry() {
        keeper().takeOver(for: standard)
        system.state.withLock { $0.stubborn = [2] }
        keeper().repair()
        #expect(system.off == [2] && record as? [Int] == [2])
        keeper().handBack()
        #expect(record as? [Int] == [2])
        system.state.withLock { $0.stubborn = [] }
        keeper().repair()
        #expect(system.off.isEmpty && record == nil)
    }

    @Test func aDamagedRecordTouchesNothingElse() {
        for damaged in [["x", 5000, -1, 64], "1", 27, ["1": 2], []] as [Any] {
            defaults.set(damaged, forKey: SystemShortcutKeeper.recordKey)
            keeper().repair()
            #expect(system.state.withLock(\.changes).isEmpty && record == nil)
        }
        defaults.set([64, 27, "a", 27, 1] as [Any], forKey: SystemShortcutKeeper.recordKey)
        keeper().repair()
        #expect(system.state.withLock(\.changes) == [1, 27] && record == nil)
    }

    // MARK: - Ending

    @Test func onceFinishedNothingIsTurnedOffAnyMore() {
        let keeper = keeper()
        keeper.takeOver(for: standard)
        keeper.finish()
        #expect(system.off.isEmpty && record == nil)
        keeper.takeOver(for: standard)
        keeper.takeOverAll()
        #expect(system.off.isEmpty && record == nil)
    }

    /// Guards of the tests that send this process a signal, never let go. A signal sent to a
    /// process is delivered when its main thread next takes it, which can be after the test is
    /// over. A guard that had gone by then would have put back the default action, and the
    /// signal would end the test run.
    @MainActor private static var guards: [TerminationGuard] = []

    @Test func beingToldToStopHandsBackAndThenEnds() async {
        let keeper = keeper()
        keeper.takeOver(for: standard)
        // SIGUSR2 stands in for SIGTERM, and the end is only noted.
        let (ends, end) = AsyncStream.makeStream(of: (Int32, Bool).self)
        let guardian = TerminationGuard(signals: [SIGUSR2]) { [system] in
            end.yield(($0, system.off.isEmpty))
        } lastWork: {
            keeper.finish()
        }
        await MainActor.run { Self.guards.append(guardian) }
        kill(getpid(), SIGUSR2)
        let first = await ends.first { _ in true }
        #expect(first?.0 == SIGUSR2 && first?.1 == true && record == nil)
    }

    @Test func lastWorkThatHangsDoesNotKeepTheProcess() async {
        let (ends, end) = AsyncStream.makeStream(of: Int32.self)
        let release = DispatchSemaphore(value: 0)
        let guardian = TerminationGuard(signals: [SIGUSR1]) {
            end.yield($0)
        } lastWork: {
            release.wait()
        }
        await MainActor.run { Self.guards.append(guardian) }
        kill(getpid(), SIGUSR1)
        #expect(await ends.first { _ in true } == SIGUSR1)
        release.signal()
    }
}
