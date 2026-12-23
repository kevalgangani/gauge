import SystemKit
import Testing

@testable import BatteryFeature

@Suite struct BatteryTextTests {
    @Test func contextLines() {
        #expect(BatteryText.duration(minutes: 38) == "38 min")
        #expect(BatteryText.context(state: .charging, minutes: 38) == "Charging · Full in 38 min")
        #expect(BatteryText.context(state: .charging, minutes: nil) == "Charging")
        #expect(
            BatteryText.context(state: .discharging, minutes: 192)
                == "On Battery · \(BatteryText.duration(minutes: 192)) left")
        #expect(BatteryText.context(state: .discharging, minutes: nil) == "On Battery · Calculating…")
        #expect(BatteryText.context(state: .notCharging, minutes: nil) == "Plugged In · Not Charging")
        #expect(BatteryText.context(state: .charged, minutes: nil) == "Plugged In · Fully Charged")
    }

    @Test func conditionUsesSystemSettingsTerms() {
        #expect(BatteryText.condition(.normal) == "Normal")
        #expect(BatteryText.condition(.serviceRecommended) == "Service Recommended")
    }

    @Test func rateLabelFollowsSign() {
        #expect(BatteryText.rate(watts: 12.34) == BatteryRate(label: "Charging", value: "12.3 W"))
        #expect(BatteryText.rate(watts: -8.06) == BatteryRate(label: "Discharging", value: "8.1 W"))
        // |w| < 0.05 is idle.
        #expect(BatteryText.rate(watts: 0.01) == BatteryRate(label: "Battery Power", value: "0 W"))
        #expect(BatteryText.rate(watts: nil) == BatteryRate(label: "Battery Power", value: "—"))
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

    @Test func adapterText() {
        #expect(
            BatteryText.adapter(PowerAdapterDetails(watts: 140, name: "140W USB-C Power Adapter"))
                == "140W USB-C Power Adapter")
        #expect(BatteryText.adapter(PowerAdapterDetails(watts: 140, name: nil)) == "140 W")
        #expect(BatteryText.adapter(nil) == "Not Connected")
    }

    @Test func powerSourceNamesAdapterOrBattery() {
        #expect(BatteryText.powerSource(isOnACPower: true) == "Power Adapter")
        #expect(BatteryText.powerSource(isOnACPower: false) == "Battery")
    }
}
