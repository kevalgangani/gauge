import Foundation
import Testing

@testable import SystemKit

@Suite struct AccessoryBatteriesTests {
    @Test func normalizesAddresses() {
        #expect(AccessoryBatteries.normalizedAddress("00-81-2A-9C-7C-07") == "00:81:2a:9c:7c:07")
        #expect(AccessoryBatteries.normalizedAddress("00:81:2A:9C:7C:07") == "00:81:2a:9c:7c:07")
    }

    @Test func readsABatteryFromRegistryProperties() {
        let battery = AccessoryBatteries.battery(from: [
            "BatteryPercent": 50, "DeviceAddress": "00-81-2a-9c-7c-07", "Product": "Magic Mouse",
        ])
        #expect(battery == HIDAccessoryBattery(address: "00:81:2a:9c:7c:07", product: "Magic Mouse", percent: 50))
    }

    /// The Magic Mouse reports an empty product name; the address still identifies it.
    @Test func emptyOrMissingProductIsEmpty() {
        let battery = AccessoryBatteries.battery(from: ["BatteryPercent": 50, "DeviceAddress": "00-81"])
        #expect(battery?.product == "")
    }

    @Test func servicesWithoutALevelOrAddressAreSkipped() {
        #expect(AccessoryBatteries.battery(from: ["DeviceAddress": "00-81", "Product": "Keyboard"]) == nil)
        #expect(AccessoryBatteries.battery(from: ["BatteryPercent": 80, "Product": "Internal"]) == nil)
        #expect(AccessoryBatteries.battery(from: ["BatteryPercent": 140, "DeviceAddress": "00-81"]) == nil)
    }

    @Test func readingNeverCrashes() {
        _ = AccessoryBatteries.read()
    }
}
