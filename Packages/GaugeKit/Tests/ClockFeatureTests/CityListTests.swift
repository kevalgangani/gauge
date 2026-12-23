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
        settings.menuBarOrder = [id, "clock"]
        settings.combinedEntries = [CombinedEntry(templateID: id, style: .stack)]
        var listed = 0
        harness.monitor.observeMenuBarItems { listed += 1 }
        #expect(harness.preferences.replace(city: "Asia/Tokyo", with: "Europe/London"))
        #expect(harness.preferences.cities == ["Europe/London", "Europe/Paris"])
        #expect(listed == 1)
        let items = harness.monitor.menuBarItems
        #expect(items.map(\.id) == ["clock", id, "clock.city.Europe/Paris"])
        #expect(String(localized: items[1].title) == "London")
        #expect(items[1].reading().pair?.top.valueText == "London")
        #expect(settings.isEnabled(itemID: id, default: false))
        #expect(settings.style(itemID: id, default: .stack) == .text)
        #expect(settings.menuBarOrder == [id, "clock"])
        let entry = try #require(settings.combinedEntries.first)
        let shown = try #require(items.first { $0.id == entry.templateID })
        #expect(shown.reading().pair?.top.valueText == "London")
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

    @Test(arguments: [
        ("Asia/Calcutta", "Asia/Kolkata"), ("Asia/Kolkata", "Asia/Calcutta"), ("GMT", "UTC"), ("Etc/UTC", "GMT"),
    ])
    func oneCityUnderTwoNamesIsListedOnce(saved: String, other: String) throws {
        let harness = try ClockHarness(cities: [saved, "Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        #expect(!harness.preferences.add(city: other))
        #expect(!harness.preferences.replace(city: "Asia/Tokyo", with: other))
        #expect(harness.preferences.cities == [saved, "Asia/Tokyo"])
    }

    @Test func aCityIsRemovedUnderAnyNameOfItsZone() throws {
        let harness = try ClockHarness(cities: ["Asia/Calcutta", "Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        harness.preferences.remove(city: "Asia/Kolkata")
        #expect(harness.preferences.cities == ["Asia/Tokyo"])
    }

    /// A zone this macOS doesn't know, from a newer one perhaps, has no row to drag.
    @Test func reorderingKeepsAnUnknownZoneInItsPlace() throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo", "Moon/Base", "Europe/Paris", "Europe/London"])
        defer { harness.store.cleanUp() }
        harness.preferences.move(city: "Europe/London", to: 0)
        #expect(harness.preferences.cities == ["Europe/London", "Moon/Base", "Asia/Tokyo", "Europe/Paris"])
        harness.preferences.move(city: "Europe/London", to: 9)
        #expect(harness.preferences.cities == ["Asia/Tokyo", "Moon/Base", "Europe/Paris", "Europe/London"])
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
