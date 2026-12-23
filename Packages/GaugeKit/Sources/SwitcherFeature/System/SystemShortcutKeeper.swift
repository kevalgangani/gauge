import CoreGraphics
import Foundation
import GaugeCore
import os

/// macOS's own shortcuts, as far as the switcher touches them. Tests use made-up ones.
protocol SystemShortcuts: Sendable {
    func isEnabled(_ id: Int32) -> Bool?
    func keys(of id: Int32) -> (keyCode: UInt16, modifiers: UInt32)?
    /// Returns whether macOS accepted the change.
    func setEnabled(_ id: Int32, _ isEnabled: Bool) -> Bool
}

/// The real ones.
struct RealSystemShortcuts: SystemShortcuts {
    func isEnabled(_ id: Int32) -> Bool? { WindowServer.isSymbolicHotKeyEnabled(id) }
    func keys(of id: Int32) -> (keyCode: UInt16, modifiers: UInt32)? { WindowServer.symbolicHotKey(id) }
    func setEnabled(_ id: Int32, _ isEnabled: Bool) -> Bool { WindowServer.setSymbolicHotKey(id, enabled: isEnabled) }
}

/// Turns macOS's own ⌘Tab and its relatives off while Gauge has their keys, and on again.
///
/// macOS keeps such a change until the user logs out, even when Gauge crashes. So each shortcut is
/// put on record before it is turned off, and leaves the record only once macOS has accepted
/// turning it on: whatever happens in between, the next launch puts things right.
///
/// It can be used from any thread, since a request to quit is answered off the main one.
final class SystemShortcutKeeper: Sendable {
    /// The record's key: the numbers of the shortcuts Gauge has turned off, absent when none is.
    static let recordKey = "switcher.suppressedSystemShortcuts"
    /// The only shortcuts it ever touches: next app, previous app, next window, previous window.
    static let known: [Int32] = [1, 2, 27, 220]

    private static let logger = Log.logger(category: "switcher")

    private let shortcuts: any SystemShortcuts
    // Documented as safe to use from any thread.
    nonisolated(unsafe) private let defaults: UserDefaults
    /// Held for as long as a change takes.
    private let state = OSAllocatedUnfairLock(initialState: State())

    private struct State {
        /// Whether Gauge is ending, when nothing may be turned off any more.
        var hasFinished = false
        /// Those this process has turned off, whatever became of the record: a second copy of Gauge
        /// shares that.
        var held: Set<Int32> = []
        /// How often each was found on again although Gauge had turned it off.
        var returns: [Int32: Int] = [:]
    }

    /// How often to turn off one that something else keeps turning on. Another switcher may come
    /// and go a few times; one that insists is left to have its way, since taking turns would make
    /// ⌘Tab do something else each time. It counts anew after Gauge has handed the keys back.
    static let mostReturns = 3

    /// Creating it changes nothing.
    init(shortcuts: any SystemShortcuts = RealSystemShortcuts(), defaults: UserDefaults = .standard) {
        self.shortcuts = shortcuts
        self.defaults = defaults
    }

    /// Those of macOS's shortcuts whose keys are the same as one in `table`, or as one with ⇧ added.
    func clashes(with table: ShortcutTable) -> Set<Int32> {
        Set(
            Self.known.filter { id in
                guard let (keyCode, bits) = shortcuts.keys(of: id) else { return false }
                let flags = CGEventFlags(rawValue: UInt64(bits))
                // Function and arrow keys, from 96 up, always come with fn. Elsewhere it makes
                // another shortcut, one the switcher can't have.
                if keyCode < 96, flags.contains(.maskSecondaryFn) { return false }
                return table.match(keyCode: keyCode, modifiers: KeyModifiers(flags)) != nil
            })
    }

    /// Turns exactly the shortcuts that clash with `table` off, and any other it had back on.
    /// Called again with the same table, it puts right what others changed meanwhile.
    func takeOver(for table: ShortcutTable) {
        hold(clashes(with: table))
    }

    /// Turns all of them off, so that any keys can be pressed for a new shortcut.
    func takeOverAll() {
        hold(Set(Self.known))
    }

    /// Turns every shortcut it turned off back on.
    func handBack() {
        hold([])
    }

    /// Turns back on whatever an earlier run left off. Meant for launch, whether or not the
    /// switcher is on.
    func repair() {
        state.withLock { _ in
            let left = record
            if !left.isEmpty { Self.logger.notice("Turning macOS shortcuts back on that an earlier run left off") }
            turnOn(left)
        }
    }

    /// Hands everything back for good: Gauge is ending.
    func finish() {
        state.withLock { state in
            state.hasFinished = true
            turnOn(record)
        }
    }

    private func hold(_ wanted: Set<Int32>) {
        state.withLock { state in
            guard !state.hasFinished else { return }
            turnOn(record.filter { !wanted.contains($0) })
            state.held.formIntersection(wanted)
            if wanted.isEmpty { state.returns = [:] }
            // One the user has turned off is left alone, and so is one macOS can't tell about.
            let isOn = Self.known.filter { wanted.contains($0) && shortcuts.isEnabled($0) == true }
            for id in isOn where state.held.contains(id) { state.returns[id, default: 0] += 1 }
            let lost = Set(isOn.filter { state.returns[$0, default: 0] > Self.mostReturns })
            if !lost.isDisjoint(with: state.held) {
                Self.logger.notice("Something else keeps turning macOS's shortcuts \(lost.sorted()) on")
                state.held.subtract(lost)
                record = record.filter { !lost.contains($0) }
            }
            state.held.formUnion(turnOff(isOn.filter { !lost.contains($0) }))
        }
    }

    /// Returns those that are off now.
    private func turnOff(_ ids: [Int32]) -> [Int32] {
        guard !ids.isEmpty else { return [] }
        record += ids.filter { !record.contains($0) }
        // Normally there is no need for this. Here the record has to be out of this process
        // before the first shortcut goes off, in case the process ends right then.
        defaults.synchronize()
        let refused = ids.filter { !shortcuts.setEnabled($0, false) }
        if !refused.isEmpty {
            Self.logger.error("macOS refused to turn its shortcuts \(refused) off")
            // Turning them on again makes sure, and takes them off the record.
            turnOn(refused)
        }
        return ids.filter { !refused.contains($0) }
    }

    private func turnOn(_ ids: [Int32]) {
        let accepted = ids.filter { shortcuts.setEnabled($0, true) }
        if accepted.count < ids.count { Self.logger.error("macOS refused to turn some of its shortcuts on") }
        // Saved even when nothing was accepted: that cleans a damaged record.
        record = record.filter { !accepted.contains($0) }
    }

    /// The shortcuts that are off because of Gauge. Anything else found in its place is ignored.
    private var record: [Int32] {
        get {
            let stored = defaults.array(forKey: Self.recordKey) ?? []
            let numbers = Set(stored.compactMap { $0 as? Int })
            return Self.known.filter { numbers.contains(Int($0)) }
        }
        set {
            if newValue.isEmpty {
                if defaults.object(forKey: Self.recordKey) != nil { defaults.removeObject(forKey: Self.recordKey) }
            } else if newValue != record || defaults.array(forKey: Self.recordKey)?.count != newValue.count {
                defaults.set(newValue.map(Int.init), forKey: Self.recordKey)
            }
        }
    }
}
