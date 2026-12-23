import AppKit
import Testing

@testable import SwitcherFeature

/// The whole, as the rest of the app sees it.
@MainActor
struct AppSwitcherTests {
    private let store = TestDefaults()
    private let system = FakeSystemShortcuts()
    private let keys = FakeKeys()

    private func make() -> AppSwitcher {
        AppSwitcher(
            engine: SwitcherEngine(
                settings: SwitcherSettings(defaults: store.defaults),
                keeper: SystemShortcutKeeper(shortcuts: system, defaults: store.defaults), keys: keys
            ) { Conditions() })
    }

    @Test func creatingItChangesNothing() {
        store.defaults.set([1, 2], forKey: SystemShortcutKeeper.recordKey)
        store.defaults.set(true, forKey: "switcher.enabled")
        system.state.withLock { for id: Int32 in [1, 2] { $0.enabled[id] = false } }
        let switcher = make()
        // The tabs of its Settings page.
        #expect(switcher.tabs.map(\.id) == ["shortcuts", "appearance", "windows", "apps"])
        #expect(switcher.tabs.map { String(localized: $0.title) } == ["Shortcuts", "Appearance", "Windows", "Apps"])
        #expect(switcher.isEnabled && system.off == [1, 2] && keys.state.withLock(\.starts) == 0)
        #expect(store.defaults.array(forKey: SystemShortcutKeeper.recordKey) as? [Int] == [1, 2])
    }

    @Test func launchingRepairsEvenWhileOff() {
        store.defaults.set([1, 2, 99], forKey: SystemShortcutKeeper.recordKey)
        system.state.withLock { for id: Int32 in [1, 2, 27] { $0.enabled[id] = false } }
        let switcher = make()
        switcher.apply()
        #expect(!switcher.isEnabled && system.off == [27] && keys.state.withLock(\.starts) == 0)
        #expect(store.defaults.object(forKey: SystemShortcutKeeper.recordKey) == nil)
    }

    /// The signal was on its way when a password field took the keys.
    @Test func aShortcutThatArrivesTooLateOpensNothing() {
        let engine = SwitcherEngine(
            settings: SwitcherSettings(defaults: store.defaults),
            keeper: SystemShortcutKeeper(shortcuts: system, defaults: store.defaults), keys: keys
        ) { Conditions() }
        engine.handle(.open(.init(slot: .apps, isBackwards: false), session: 1))
        #expect(!engine.gate.isWatching && engine.controller.session == nil)
    }

    @Test func turningItOnSavesAndTriesToStart() {
        // Without permission, so it goes no further than trying.
        keys.state.withLock { $0.canStart = false }
        let switcher = make()
        switcher.apply()
        switcher.isEnabled = true
        #expect(store.defaults.object(forKey: "switcher.enabled") as? Bool == true)
        #expect(system.off.isEmpty && keys.state.withLock { $0.table.shortcuts.count } == 2)
        switcher.isEnabled = false
        #expect(store.defaults.object(forKey: "switcher.enabled") as? Bool == false)
    }
}
