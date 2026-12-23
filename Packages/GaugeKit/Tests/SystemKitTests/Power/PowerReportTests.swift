import Foundation
import Testing

@testable import SystemKit

@Suite struct PowerReportTests {
    /// A power report as System Information prints it, with `text` as the maximum capacity.
    private func report(_ text: String) -> Data {
        Data(
            """
            {"SPPowerDataType": [
              {"_name": "sppower_information", "AC Power": {"Sleep On Power Button": "Yes"}},
              {"_name": "spbattery_information",
               "sppower_battery_health_info": {
                 "sppower_battery_cycle_count": 175, "sppower_battery_health": "Good",
                 "sppower_battery_health_maximum_capacity": "\(text)"}}
            ]}
            """.utf8)
    }

    @Test(arguments: [("89%", 0.89), ("100%", 1), ("7%", 0.07), ("89 %", 0.89), ("%89", 0.89), ("٨٩٪", 0.89)])
    func readsTheMaximumCapacityInAnyLanguage(text: String, fraction: Double) {
        #expect(PowerReport.maximumCapacity(in: report(text)) == fraction)
    }

    @Test(arguments: ["", "Unknown", "0%", "101%", "88.97%"])
    func rejectsAnythingThatIsNoWholePercentage(text: String) {
        #expect(PowerReport.maximumCapacity(in: report(text)) == nil)
    }

    @Test func aReportWithoutABatteryHasNone() {
        #expect(PowerReport.maximumCapacity(in: Data(#"{"SPPowerDataType": [{"_name": "x"}]}"#.utf8)) == nil)
        #expect(PowerReport.maximumCapacity(in: Data("not JSON".utf8)) == nil)
    }
}
