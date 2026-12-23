import Foundation
import Testing

@testable import GaugeCore

@Suite @MainActor struct SettingsStoreTests {
    /// An empty suite named after the calling test (and `variant`, for parameterized tests).
    ///
    /// Callers remove the domain on teardown. macOS still keeps an empty plist for every
    /// suite it has written, so the name is stable rather than a UUID: each test reuses one
    /// file instead of leaving a new one in ~/Library/Preferences on every run.
    private func makeDefaults(
        _ test: String = #function, variant: String = ""
    ) throws -> (UserDefaults, String) {
        let id = (test + variant).filter { $0.isLetter || $0.isNumber }
        let name = "test.gauge.SettingsStoreTests.\(id)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return (defaults, name)
    }

    @Test func settingsDefaultsAndValidation() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        #expect(s.isEnabled(itemID: "cpu", default: true))
        s.setEnabled(false, itemID: "cpu")
        #expect(!s.isEnabled(itemID: "cpu", default: true))
        #expect(s.interval == .seconds(2))
        // Anything stored that isn't a speed reads as the nearest one.
        d.set(7, forKey: "sampling.intervalSeconds")
        #expect(s.interval == .seconds(5))
        s.interval = .seconds(5)
        #expect(s.interval == .seconds(5))
        #expect(s.temperatureUnit == .celsius)
    }

    /// The keys are written out: a renamed one would send every standing alert again.
    @Test func theLastAlertIsSavedPerItemAndForgotten() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        #expect(s.alertRecord(itemID: "disk") == nil)
        let record = AlertRecord(lastSent: Date(timeIntervalSince1970: 1_000_000), hasReturned: true)
        s.setAlertRecord(record, itemID: "disk")
        #expect(s.alertRecord(itemID: "disk") == record)
        #expect(s.alertRecord(itemID: "cpu") == nil)
        #expect(d.object(forKey: "item.disk.alert.lastSent") as? Date == record.lastSent)
        #expect(d.bool(forKey: "item.disk.alert.hasReturned"))
        s.setAlertRecord(nil, itemID: "disk")
        #expect(d.persistentDomain(forName: name)?.isEmpty ?? true)
    }

    @Test func menuBarOrderIsEmptyUntilSavedAndRoundTrips() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        #expect(s.menuBarOrder.isEmpty)
        s.menuBarOrder = ["network", "cpu"]
        #expect(SettingsStore(defaults: d).menuBarOrder == ["network", "cpu"])
    }

    @Test func menuBarOrderOfTheWrongTypeReadsAsEmpty() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        d.set("cpu", forKey: "menuBar.order")
        #expect(SettingsStore(defaults: d).menuBarOrder.isEmpty)
    }

    @Test func knownDevicesRoundTrip() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        #expect(s.knownDevices.isEmpty)
        s.knownDevices = ["00:81:2a:9c:7c:07": KnownDevice(name: "Keval’s Magic Mouse", kind: "mouse")]
        #expect(SettingsStore(defaults: d).knownDevices["00:81:2a:9c:7c:07"]?.name == "Keval’s Magic Mouse")
    }

    /// The decoded devices are kept between reads, so a write from another store must still show.
    @Test func knownDevicesFollowAnotherStoresWrites() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let reader = SettingsStore(defaults: d)
        let writer = SettingsStore(defaults: d)
        writer.knownDevices = ["a": KnownDevice(name: "One", kind: "mouse")]
        #expect(reader.knownDevices["a"]?.name == "One")
        writer.knownDevices = ["a": KnownDevice(name: "Two", kind: "mouse")]
        #expect(reader.knownDevices["a"]?.name == "Two")
        d.removeObject(forKey: "devices.known")
        #expect(reader.knownDevices.isEmpty)
    }

    @Test func unreadableKnownDevicesAreEmpty() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        d.set("x", forKey: "devices.known")
        #expect(SettingsStore(defaults: d).knownDevices.isEmpty)
        d.set(Data("not json".utf8), forKey: "devices.known")
        #expect(SettingsStore(defaults: d).knownDevices.isEmpty)
    }

    @Test func invalidIntervalIsIgnored() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        s.interval = .seconds(5)
        s.interval = .seconds(4)
        #expect(s.interval == .seconds(5))
        #expect(d.integer(forKey: "sampling.intervalSeconds") == 5)
    }

    @Test func temperatureUnitPersistsAndFallsBack() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        s.temperatureUnit = .fahrenheit
        #expect(d.string(forKey: "display.temperatureUnit") == "fahrenheit")
        #expect(SettingsStore(defaults: d).temperatureUnit == .fahrenheit)
        d.set("kelvin", forKey: "display.temperatureUnit")
        #expect(s.temperatureUnit == .celsius)
    }

    @Test func currentTemperatureUnitMatchesInstanceProperty() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        #expect(SettingsStore.currentTemperatureUnit(in: d) == .celsius)
        let s = SettingsStore(defaults: d)
        s.temperatureUnit = .fahrenheit
        #expect(SettingsStore.currentTemperatureUnit(in: d) == .fahrenheit)
        #expect(SettingsStore.currentTemperatureUnit(in: d) == s.temperatureUnit)
        d.set("kelvin", forKey: "display.temperatureUnit")
        #expect(SettingsStore.currentTemperatureUnit(in: d) == .celsius)
    }

    @Test func itemKeyFormat() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        s.setEnabled(true, itemID: "gpu")
        #expect(d.object(forKey: "item.gpu.enabled") as? Bool == true)
    }
}

extension SettingsStoreTests {
    @Test func styleRoundTripsAndDefaults() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        #expect(s.style(itemID: "cpu", default: .value) == .value)
        s.setStyle(.ring, itemID: "cpu")
        #expect(s.style(itemID: "cpu", default: .value) == .ring)
        d.set("bogus", forKey: "item.cpu.style")
        #expect(s.style(itemID: "cpu", default: .graph) == .graph)
    }
}

extension SettingsStoreTests {
    @Test func displayOptionsDefaultAndRoundTrip() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        let rule = WarningRule(
            comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9,
            defaultEnabled: false)
        #expect(!s.showValue(itemID: "cpu"))
        s.setShowValue(true, itemID: "cpu")
        #expect(s.showValue(itemID: "cpu"))
        #expect(d.object(forKey: "item.cpu.showValue") as? Bool == true)
        #expect(!s.warningEnabled(itemID: "cpu", default: false))
        #expect(s.warningEnabled(itemID: "cpu", default: true))
        s.setWarningEnabled(true, itemID: "cpu")
        #expect(s.warningEnabled(itemID: "cpu", default: false))
        #expect(d.object(forKey: "item.cpu.warning.enabled") as? Bool == true)
        #expect(s.warningThreshold(itemID: "cpu", rule: rule) == 0.9)
        s.setWarningThreshold(3, itemID: "cpu")
        #expect(s.warningThreshold(itemID: "cpu", rule: rule) == 1)
        s.setWarningThreshold(0.7, itemID: "cpu")
        #expect(s.warningThreshold(itemID: "cpu", rule: rule) == 0.7)
        d.set("graph", forKey: "item.cpu.style")
        #expect(s.style(itemID: "cpu", default: .value) == .graph)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func nonFiniteStoredThresholdReadsAsTheDefault(stored: Double) throws {
        let (d, name) = try makeDefaults(variant: "\(stored)")
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        let rule = WarningRule(
            comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9,
            defaultEnabled: false)
        d.set(stored, forKey: "item.cpu.warning.threshold")
        #expect(s.warningThreshold(itemID: "cpu", rule: rule) == 0.9)
    }

    @Test func keepsHistoryDefaultsToOnAndPersists() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        #expect(s.keepsHistory)
        s.keepsHistory = false
        #expect(!SettingsStore(defaults: d).keepsHistory)
        #expect(d.object(forKey: "history.enabled") as? Bool == false)
    }

    @Test func hasSeenWelcomeDefaultsToOffAndPersists() throws {
        let (d, name) = try makeDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        #expect(!s.hasSeenWelcome)
        s.hasSeenWelcome = true
        #expect(SettingsStore(defaults: d).hasSeenWelcome)
        #expect(d.object(forKey: "hasSeenWelcome") as? Bool == true)
    }
}
