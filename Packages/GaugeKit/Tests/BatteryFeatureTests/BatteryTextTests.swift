import SystemKit
import Testing

@testable import BatteryFeature

@Suite struct BatteryTextTests {
    @Test(
        arguments: [
            (ChargingState.charging, "Charging"), (.discharging, "On battery"), (.notCharging, "Not charging"),
            (.charged, "Fully charged"),
        ])
    func theOverviewSaysTheState(state: ChargingState, title: String) {
        #expect(BatteryText.stateName(state) == title)
    }

    @Test func withoutATimeItSaysWhy() {
        #expect(BatteryText.stateDetail(.charging, minutes: 38) == "Full in 38 min")
        for state in [ChargingState.charging, .discharging] {
            #expect(BatteryText.stateDetail(state, minutes: nil) == "Calculating…")
        }
        for state in [ChargingState.notCharging, .charged] {
            #expect(BatteryText.stateDetail(state, minutes: nil) == "Plugged in")
        }
    }

    @Test func onBatteryTheTimeLeftIsGiven() {
        #expect(BatteryText.duration(minutes: 38) == "38 min")
        #expect(
            BatteryText.stateDetail(.discharging, minutes: 192) == "\(BatteryText.duration(minutes: 192)) left")
    }

    @Test func conditionUsesSystemSettingsTerms() {
        #expect(BatteryText.condition(.normal) == "Normal")
        #expect(BatteryText.condition(.serviceRecommended) == "Service recommended")
    }

    @Test func rateLabelFollowsSign() {
        #expect(BatteryText.rate(watts: 12.34) == BatteryRate(label: "Charging at", value: "12.3 W"))
        #expect(BatteryText.rate(watts: -8.06) == BatteryRate(label: "Discharging at", value: "8.1 W"))
        // |w| < 0.05 is idle.
        #expect(BatteryText.rate(watts: 0.01) == BatteryRate(label: "Battery power", value: "0 W"))
        #expect(BatteryText.rate(watts: nil) == BatteryRate(label: "Battery power", value: "—"))
    }

    @Test func rateLabelResourceMatchesRateLabel() {
        for watts in [12.34, -8.06, 0.01, nil] {
            #expect(String(localized: BatteryText.rateLabel(watts: watts)) == BatteryText.rate(watts: watts).label)
        }
    }

    /// Two decimals below 10 W, so quiet apps can be told apart, and never "0.00 W".
    @Test(arguments: [
        (12.34, "12.3 W"), (9.996, "10.0 W"), (5.123, "5.12 W"), (0.07, "0.07 W"), (0.01, "0.01 W"),
        (0.0099, "< 0.01 W"), (0.000_1, "< 0.01 W"),
    ])
    func energyUseText(watts: Double, expected: String) {
        #expect(BatteryText.energyUse(watts: watts) == expected)
    }

    /// The board's "96 W adapter"; macOS's name for it stands in where it gives no watts.
    @Test func theSourceNamesTheAdapterOrTheBattery() {
        let named = PowerAdapterDetails(watts: 96, name: "96W USB-C Power Adapter")
        #expect(BatteryText.source(isOnACPower: true, adapter: named) == "96 W adapter")
        #expect(
            BatteryText.source(isOnACPower: true, adapter: PowerAdapterDetails(watts: nil, name: "USB-C Display"))
                == "USB-C Display")
        #expect(BatteryText.source(isOnACPower: true, adapter: nil) == "Power adapter")
        #expect(BatteryText.source(isOnACPower: false, adapter: nil) == "Battery")
    }

    @Test func capacitiesAreInMilliampHours() {
        #expect(BatteryText.capacity(milliampHours: 7905) == "7,905 mAh")
    }
}
