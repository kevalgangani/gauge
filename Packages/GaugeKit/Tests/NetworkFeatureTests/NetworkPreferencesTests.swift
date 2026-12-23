import Foundation
import Testing

@testable import NetworkFeature

@Suite @MainActor struct NetworkPreferencesTests {
    @Test func preferencesDefaultAndPersist() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = NetworkPreferences(defaults: defaults)
        #expect(!preferences.showWiFiName)
        #expect(preferences.showInactiveAdapters)
        #expect(!preferences.showPublicAddress)

        preferences.showWiFiName = true
        preferences.showInactiveAdapters = false
        preferences.showPublicAddress = true
        #expect(defaults.object(forKey: "network.showWiFiName") as? Bool == true)
        #expect(defaults.object(forKey: "network.showInactiveAdapters") as? Bool == false)
        #expect(defaults.object(forKey: "network.showPublicAddress") as? Bool == true)
        let reloaded = NetworkPreferences(defaults: defaults)
        #expect(reloaded.showWiFiName)
        #expect(!reloaded.showInactiveAdapters)
        #expect(reloaded.showPublicAddress)
    }

    @Test func processesAreGroupedByAppUntilTurnedOff() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(NetworkPreferences(defaults: defaults).groupsProcesses)
        NetworkPreferences(defaults: defaults).groupsProcesses = false
        #expect(defaults.object(forKey: "network.groupsProcesses") as? Bool == false)
        #expect(!NetworkPreferences(defaults: defaults).groupsProcesses)
    }

    @Test func reportsEveryStoredChange() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = NetworkPreferences(defaults: defaults)
        var changes = 0
        preferences.onChange = { changes += 1 }
        preferences.showWiFiName = true
        preferences.showInactiveAdapters = false
        preferences.showPublicAddress = true
        #expect(changes == 3)
    }

    @Test func theServiceDefaultsToFreeIPAPIAndPersists() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = NetworkPreferences(defaults: defaults)
        #expect(preferences.publicAddressService == .freeIPAPI)
        preferences.publicAddressService = .ipinfo
        #expect(defaults.string(forKey: "network.publicAddressService") == "ipinfo")
        #expect(NetworkPreferences(defaults: defaults).publicAddressService == .ipinfo)
        defaults.set("ip-api", forKey: "network.publicAddressService")
        #expect(NetworkPreferences(defaults: defaults).publicAddressService == .freeIPAPI)
    }
}

@Suite @MainActor struct NetworkRatePreferencesTests {
    @Test func rateOptionsDefaultToTodaysBehaviour() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = NetworkPreferences(defaults: defaults)
        #expect(preferences.addsAllInterfaces)
        #expect(preferences.rateInterface == nil)
        #expect(preferences.rateFormat == .standard)
        #expect(!preferences.showBSDNames)
        #expect(preferences.graphLayout == .centred)
    }

    @Test func rateOptionsPersist() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = NetworkPreferences(defaults: defaults)
        preferences.addsAllInterfaces = false
        preferences.rateInterface = "en7"
        preferences.rateUnit = .megabytes
        preferences.rateDecimals = 2
        preferences.showBSDNames = true
        preferences.graphLayout = .overlaid
        let reloaded = NetworkPreferences(defaults: defaults)
        #expect(!reloaded.addsAllInterfaces)
        #expect(reloaded.rateInterface == "en7")
        #expect(reloaded.rateFormat == RateFormatOptions(unit: .megabytes, decimals: 2))
        #expect(reloaded.showBSDNames)
        #expect(reloaded.graphLayout == .overlaid)
        reloaded.rateInterface = nil
        reloaded.rateDecimals = nil
        let automatic = NetworkPreferences(defaults: defaults)
        #expect(automatic.rateInterface == nil)
        #expect(automatic.rateDecimals == nil)
    }

    @Test func invalidValuesFallBack() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(7, forKey: "network.rateDecimals")
        defaults.set("bits", forKey: "network.rateUnit")
        defaults.set("stacked", forKey: "network.graphLayout")
        let preferences = NetworkPreferences(defaults: defaults)
        #expect(preferences.rateFormat == .standard)
        #expect(preferences.graphLayout == .centred)
        preferences.rateDecimals = 5
        #expect(preferences.rateDecimals == nil)
    }
}
