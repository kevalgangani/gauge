import Foundation
import Testing

@testable import GaugeUI

/// Pins what Gauge calls the list in System Settings, which macOS has renamed twice.
@Suite struct AccessibilityListTests {
    @Test(arguments: [
        (14, 0, "Accessibility"), (15, 7, "Accessibility"), (26, 0, "Accessibility"), (26, 9, "Accessibility"),
        (27, 0, "Device Control and Data Access"), (27, 2, "Device Control and Data Access"),
        (27, 3, "System & App Protection Override"), (27, 4, "System & App Protection Override"),
        (28, 0, "System & App Protection Override"),
    ])
    func itsNameIsTheOneOfThisMacOS(_ major: Int, _ minor: Int, _ name: String) {
        let version = OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 1)
        var resource = AccessibilityList.name(on: version)
        resource.locale = Locale(identifier: "en")
        #expect(String(localized: resource) == name)
    }

    @Test func thisMacsOwnVersionCounts() {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        #expect(String(localized: AccessibilityList.name) == String(localized: AccessibilityList.name(on: version)))
    }
}
