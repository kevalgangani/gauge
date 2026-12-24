import Foundation
import GaugeTestSupport
import Testing

@testable import GaugeCore

@Suite @MainActor struct UpdateFrequencyTests {
    @Test func speedsRunFromVerySlowToFast() {
        #expect(UpdateFrequency.allCases == [.verySlow, .slow, .medium, .fast])
        #expect(UpdateFrequency.allCases.map(\.seconds) == [5, 3, 2, 1])
        #expect(UpdateFrequency.medium.interval == .seconds(2))
    }

    @Test(arguments: [
        (1, UpdateFrequency.fast), (2, .medium), (3, .slow), (5, .verySlow), (4, .verySlow), (10, .verySlow),
        (0, .medium), (-3, .medium),
    ])
    func storedSecondsMapToTheNearestSpeed(seconds: Int, expected: UpdateFrequency) {
        #expect(UpdateFrequency(nearestSeconds: seconds) == expected)
    }

    @Test func storeMigratesOldIntervalsAndRoundTrips() throws {
        let defaults = TestDefaults().defaults
        let store = SettingsStore(defaults: defaults)
        #expect(store.updateFrequency == .medium)
        defaults.set(1, forKey: "sampling.intervalSeconds")
        #expect(store.updateFrequency == .fast)
        defaults.set(5, forKey: "sampling.intervalSeconds")
        #expect(store.updateFrequency == .verySlow)
        // A corrupt value below a second reads as the default, not the fastest speed.
        defaults.set(0, forKey: "sampling.intervalSeconds")
        #expect(store.updateFrequency == .medium)
        store.updateFrequency = .slow
        #expect(defaults.integer(forKey: "sampling.intervalSeconds") == 3)
        #expect(store.updateFrequency.interval == .seconds(3))
    }
}
