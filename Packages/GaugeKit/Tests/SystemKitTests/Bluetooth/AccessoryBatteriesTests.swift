import Foundation
import Testing

@testable import SystemKit

@Suite struct AccessoryBatteriesTests {
    @Test func normalizesAddresses() {
        #expect(AccessoryBatteries.normalizedAddress("3C-22-FB-0A-1B-2C") == "3c:22:fb:0a:1b:2c")
        #expect(AccessoryBatteries.normalizedAddress("3C:22:FB:0A:1B:2C") == "3c:22:fb:0a:1b:2c")
    }

    @Test func readsABatteryFromRegistryProperties() {
        let battery = AccessoryBatteries.battery(from: [
            "BatteryPercent": 50, "DeviceAddress": "3c-22-fb-0a-1b-2c", "Product": "Magic Mouse",
        ])
        #expect(battery == HIDAccessoryBattery(address: "3c:22:fb:0a:1b:2c", product: "Magic Mouse", percent: 50))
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
