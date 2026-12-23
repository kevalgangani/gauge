import AppKit
import Foundation
import GaugeTestSupport
import Testing

@testable import KeepAwakeFeature

/// Presses the dropdown's controls and reads what VoiceOver would.
@Suite @MainActor struct KeepAwakeViewTests {
    private func element(_ label: String, in view: HostedView) async throws -> AccessibilityElement {
        try #require(try await view.elements().first { $0.label == label }, "\(label)")
    }

    @Test(arguments: [
        ("30 Minutes", KeepAwakeDuration.thirtyMinutes), ("1 Hour", .oneHour), ("2 Hours", .twoHours),
        ("5 Hours", .fiveHours), ("Until I Turn It Off", .untilTurnedOff),
    ])
    func eachRowStartsItsOwnTime(title: String, duration: KeepAwakeDuration) async throws {
        let harness = try Harness()
        let view = HostedView(harness.monitor.detailView)
        try await element(title, in: view).press()
        #expect(harness.model.duration == duration)
        #expect(try await element(title, in: view).isSelected)
    }

    @Test func theSwitchKeepsTheDisplayOnToo() async throws {
        let harness = try Harness()
        harness.model.turnOn(.oneHour)
        let view = HostedView(harness.monitor.detailView)
        let toggle = try await element("Keep the display on too", in: view)
        inOwnRunLoop { toggle.press() }
        #expect(harness.preferences.keepsDisplayOn)
        #expect(harness.sleep.heldKinds == [.display])
        #expect(try await element("Keep the display on too", in: view).text == "1")
    }

    @Test func turnOffTurnsItOffAndIsDisabledThen() async throws {
        let harness = try Harness()
        harness.model.turnOn(.oneHour)
        let view = HostedView(harness.monitor.detailView)
        #expect(try await element("Turn Off", in: view).isEnabled)
        try await element("Turn Off", in: view).press()
        #expect(!harness.model.isOn)
        #expect(!(try await element("Turn Off", in: view).isEnabled))
    }

    @Test func theRingSaysTheTimeLeftInWords() async throws {
        let harness = try Harness()
        harness.model.turnOn(.fiveHours)
        harness.clock.advance(by: .minutes(20))
        let view = HostedView(harness.monitor.detailView)
        // The ring draws "4:40 hours".
        #expect(try await element("Time left", in: view).text == "4 hours, 40 minutes")
    }

    /// With no time to count down, "Time left, Off" would make no sense.
    @Test func theRingWithoutATimeIsNamedForTheModule() async throws {
        let harness = try Harness()
        let view = HostedView(harness.monitor.detailView)
        func ring() async throws -> String? {
            try await view.elements().first { $0.role == "AXImage" }.map { "\($0.label), \($0.text)" }
        }
        #expect(try await ring() == "Keep Awake, Off")
        harness.model.turnOn(.untilTurnedOff)
        #expect(try await ring() == "Keep Awake, On")
    }

    @Test func theEndTimeFollowsTheWallClockWhenItIsSet() throws {
        let harness = try Harness()
        harness.model.turnOn(.oneHour)
        let end = try #require(harness.model.endDate)
        harness.clock.dateOffset = 3600
        harness.clock.advance(by: .minutes(1))
        #expect(harness.model.endDate == end + 3600)
    }

    @Test func onlyAChangedBatteryLimitForgetsWhyItStopped() throws {
        let harness = try Harness(battery: .inUse(15))
        harness.model.turnOn(.oneHour)
        let notice = try #require(harness.model.notice)
        harness.preferences.keepsDisplayOn = true
        #expect(harness.model.notice == notice)
        harness.preferences.batteryLimit = .ten
        #expect(harness.model.notice == nil)
    }
}
