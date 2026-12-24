import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import GaugeFeatures

/// The Clock's module switch starts off and its local time on, so that one switch shows the clock.
@Suite @MainActor struct ClockStartsOffTests {
    private let store = TestDefaults()

    /// `register(defaults:)` is shared by the whole process: a default another test registered
    /// would answer for this one's migration.
    private func forgetTheRegisteredDefault() {
        var registered = UserDefaults.standard.volatileDomain(forName: UserDefaults.registrationDomain)
        registered["module.clock.enabled"] = nil
        UserDefaults.standard.setVolatileDomain(registered, forName: UserDefaults.registrationDomain)
    }

    private func shown(_ features: [any Feature]) -> [String] {
        let clock = features.filter { $0.featureID == "clock" }
        return MenuBarLayout.instances(features: clock, settings: SettingsStore(defaults: store.defaults))
            .filter(\.isShown).map(\.id)
    }

    @Test func aNewUserHasOnlyTheClockOff() {
        defer { store.cleanUp() }
        forgetTheRegisteredDefault()
        let features = FeatureRegistry.makeAll(migrating: store.defaults)
        let settings = SettingsStore(defaults: store.defaults)
        for feature in features {
            let id = feature.featureID
            #expect(settings.isModuleEnabled(id) == (id != "clock"), "\(id)")
        }
        #expect(shown(features).isEmpty)
    }

    @Test func aUserComingFrom170HasTheClockOff() {
        defer { store.cleanUp() }
        forgetTheRegisteredDefault()
        store.defaults.set(true, forKey: "item.cpu.enabled")
        store.defaults.set(false, forKey: "module.network.enabled")
        let features = FeatureRegistry.makeAll(migrating: store.defaults)
        let settings = SettingsStore(defaults: store.defaults)
        #expect(!settings.isModuleEnabled("clock"))
        #expect(!settings.isModuleEnabled("network"))
        #expect(settings.isModuleEnabled("cpu"))
        #expect(shown(features).isEmpty)
    }

    @Test func switchingItOnShowsExactlyTheLocalTime() {
        defer { store.cleanUp() }
        forgetTheRegisteredDefault()
        let features = FeatureRegistry.makeAll(migrating: store.defaults)
        SettingsStore(defaults: store.defaults).setModuleEnabled(true, "clock")
        #expect(shown(features) == ["clock"])
    }

    /// The App Switcher isn't a module: its switch is as it was.
    @Test func theAppSwitcherIsUntouched() {
        defer { store.cleanUp() }
        forgetTheRegisteredDefault()
        let before = FeatureRegistry.makeAppSwitcher().isEnabled
        _ = FeatureRegistry.makeAll(migrating: store.defaults)
        #expect(FeatureRegistry.makeAppSwitcher().isEnabled == before)
    }
}
