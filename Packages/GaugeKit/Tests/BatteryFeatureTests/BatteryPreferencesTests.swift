import Foundation
import GaugeCore
import Testing

@testable import BatteryFeature

/// An empty defaults suite named after the calling test.
func batteryTestDefaults(_ test: String = #function) throws -> (UserDefaults, String) {
    let name = "test.gauge.BatteryFeatureTests." + test.filter { $0.isLetter || $0.isNumber }
    let defaults = try #require(UserDefaults(suiteName: name))
    defaults.removePersistentDomain(forName: name)
    return (defaults, name)
}

@Suite @MainActor struct BatteryPreferencesTests {
    @Test func defaultsKeepTodaysBehaviour() throws {
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let p = BatteryPreferences(defaults: defaults)
        #expect(!p.looksPerPowerState && !p.airPodsAsOneItem)
        #expect(p.styles.isEmpty)
        #expect(p.menuBarValue == .charge)
    }

    @Test func changesAreStored() throws {
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let p = BatteryPreferences(defaults: defaults)
        p.looksPerPowerState = true
        p.airPodsAsOneItem = true
        p.menuBarValue = .timeRemaining
        p.setStyle(.ring, for: .charging)
        p.setStyle(.bar, for: .onBattery)
        let reloaded = BatteryPreferences(defaults: defaults)
        #expect(reloaded.looksPerPowerState && reloaded.airPodsAsOneItem)
        #expect(reloaded.styles == [.charging: .ring, .onBattery: .bar])
        #expect(defaults.string(forKey: "battery.style.charging") == "ring")
        #expect(reloaded.menuBarValue == .timeRemaining)
        #expect(defaults.string(forKey: "battery.menuBarValue") == "timeRemaining")
        defaults.set("bogus", forKey: "battery.style.charged")
        defaults.set("bogus", forKey: "battery.menuBarValue")
        #expect(BatteryPreferences(defaults: defaults).styles[.charged] == nil)
        #expect(BatteryPreferences(defaults: defaults).menuBarValue == .charge)
    }
}

/// Pins which look the battery item takes in each power state.
@Suite @MainActor struct BatteryPowerStyleTests {
    @Test func powerStateFollowsAdapterAndCharging() {
        #expect(BatteryPowerState(isOnACPower: true, isCharging: true) == .charging)
        #expect(BatteryPowerState(isOnACPower: true, isCharging: false) == .charged)
        #expect(BatteryPowerState(isOnACPower: false, isCharging: false) == .onBattery)
        #expect(BatteryPowerState(isOnACPower: false, isCharging: true) == .onBattery)
    }

    @Test func eachStateTakesItsOwnStyleWhileOn() {
        let styles: [BatteryPowerState: MenuBarStyle] = [.charging: .ring, .onBattery: .bar, .charged: .graph]
        #expect(BatteryPowerState.style(for: .charging, isOn: true, styles: styles) == .ring)
        #expect(BatteryPowerState.style(for: .onBattery, isOn: true, styles: styles) == .bar)
        #expect(BatteryPowerState.style(for: .charged, isOn: true, styles: styles) == .graph)
    }

    @Test func offOrUnsetOrUnknownKeepsTheInstanceStyle() {
        let styles: [BatteryPowerState: MenuBarStyle] = [.charging: .ring]
        #expect(BatteryPowerState.style(for: .charging, isOn: false, styles: styles) == nil)
        #expect(BatteryPowerState.style(for: .charged, isOn: true, styles: styles) == nil)
        #expect(BatteryPowerState.style(for: nil, isOn: true, styles: styles) == nil)
    }

    @Test func batteryItemOverridesItsStyleOnlyWhileOn() async throws {
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = BatteryPreferences(defaults: defaults)
        let reader = FakeBatteryReader(Array(repeating: .success(batterySnapshot(state: .charging)), count: 5))
        let monitor = BatteryMonitor(
            reader: reader, deviceReader: FakeDeviceBatteryReader(), settings: SettingsStore(defaults: defaults),
            preferences: preferences)
        await monitor.model.sample()
        let item = try #require(monitor.menuBarItems.first { $0.id == "battery" })
        preferences.setStyle(.ring, for: .charging)
        #expect(item.styleOverride?() == nil)
        preferences.looksPerPowerState = true
        #expect(item.styleOverride?() == .ring)
    }
}
