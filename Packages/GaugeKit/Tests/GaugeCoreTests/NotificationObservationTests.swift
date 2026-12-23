import Foundation
import Testing

@testable import GaugeCore

@Suite @MainActor struct NotificationObservationTests {
    @Test func callsUntilCancelled() {
        let center = NotificationCenter()
        let name = Notification.Name("test.gauge.observation")
        var calls = 0
        let observation = NotificationObservation(name, center: center) { calls += 1 }
        center.post(name: name, object: nil)
        observation.cancel()
        observation.cancel()
        center.post(name: name, object: nil)
        #expect(calls == 1)
    }
}
