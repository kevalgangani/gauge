import Foundation
import GaugeCore
import GaugeTestSupport
import Testing

@testable import ClockFeature

/// Adding, replacing and removing the chosen cities, and what their menu bar items keep.
@Suite @MainActor struct CityListTests {
    @Test func aCityIsAddedAtTheEndAndOnlyOnce() throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        #expect(harness.preferences.add(city: "Europe/London"))
        #expect(!harness.preferences.add(city: "Asia/Tokyo"))
        #expect(harness.preferences.cities == ["Asia/Tokyo", "Europe/London"])
    }

    /// The item's id stays, so its switch, style and place in the menu bar stay with it.
    @Test func aReplacedCityKeepsItsPlaceAndItem() throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo", "Europe/Paris"])
        defer { harness.store.cleanUp() }
        let settings = SettingsStore(defaults: harness.store.defaults)
        let id = "clock.city.Asia/Tokyo"
        settings.setEnabled(true, itemID: id)
        settings.setStyle(.text, itemID: id)
        var listed = 0
        harness.monitor.observeMenuBarItems { listed += 1 }
        #expect(harness.preferences.replace(city: "Asia/Tokyo", with: "Europe/London"))
        #expect(harness.preferences.cities == ["Europe/London", "Europe/Paris"])
        #expect(listed == 1)
        let items = harness.monitor.menuBarItems
        #expect(items.map(\.id) == ["clock", id, "clock.city.Europe/Paris"])
        #expect(String(localized: items[1].title) == "London")
        #expect(items[1].reading().pair?.top.valueText == "London")
    }

    @Test func aCityCannotBecomeOneAlreadyListed() throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo", "Europe/Paris"])
        defer { harness.store.cleanUp() }
        #expect(!harness.preferences.replace(city: "Asia/Tokyo", with: "Europe/Paris"))
        #expect(!harness.preferences.replace(city: "Europe/Rome", with: "Europe/London"))
        #expect(harness.preferences.cities == ["Asia/Tokyo", "Europe/Paris"])
    }

    /// Tokyo's item now shows London, so Tokyo added again must not share it.
    @Test func aReplacedCityAddedAgainGetsAnItemOfItsOwn() throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        harness.preferences.replace(city: "Asia/Tokyo", with: "Europe/London")
        harness.preferences.add(city: "Asia/Tokyo")
        #expect(
            harness.monitor.menuBarItems.map(\.id) == ["clock", "clock.city.Asia/Tokyo", "clock.city.Asia/Tokyo~2"])
    }

    @Test func itemIdsOutliveTheApp() throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        harness.preferences.replace(city: "Asia/Tokyo", with: "Europe/London")
        harness.preferences.replace(city: "Europe/London", with: "Europe/Paris")
        let reread = ClockPreferences(defaults: harness.store.defaults)
        #expect(reread.cities == ["Europe/Paris"])
        #expect(reread.itemKey(of: "Europe/Paris") == "Asia/Tokyo")
        #expect(reread.itemKey(of: "Europe/London") == "Europe/London")
    }

    @Test func aRemovedCityLeavesNothingBehind() throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        harness.preferences.replace(city: "Asia/Tokyo", with: "Europe/London")
        harness.preferences.remove(city: "Europe/London")
        #expect(harness.preferences.cities.isEmpty)
        #expect(harness.preferences.itemKey(of: "Europe/London") == "Europe/London")
    }
}
