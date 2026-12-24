import Foundation
import Testing

@testable import SensorsFeature

@Suite @MainActor struct SensorsPreferencesTests {
    @Test func defaultsShowEveryGroup() throws {
        let (defaults, _) = try testDefaults()
        let preferences = SensorsPreferences(defaults: defaults)
        #expect(preferences.hiddenGroups.isEmpty)
    }

    @Test func persistsHiddenGroupsAndIgnoresUnknownRawValues() throws {
        let (defaults, _) = try testDefaults()
        defaults.set(["cpu", "bogus"], forKey: "sensors.hiddenGroups")
        #expect(SensorsPreferences(defaults: defaults).hiddenGroups == [.cpu])

        let preferences = SensorsPreferences(defaults: defaults)
        preferences.hiddenGroups = [.battery, .gpu]
        let reloaded = SensorsPreferences(defaults: defaults)
        #expect(reloaded.hiddenGroups == [.battery, .gpu])
    }
}
