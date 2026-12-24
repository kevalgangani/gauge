import AppKit
import Foundation
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import KeepAwakeFeature

/// Presses the dropdown's controls and reads what VoiceOver would.
@Suite(.survivesRunLoopStops) @MainActor struct KeepAwakeViewTests {
    private func element(_ label: String, in view: HostedView) async throws -> AccessibilityElement {
        try #require(try await view.elements().first { $0.label == label }, "\(label)")
    }

    /// Whether the element named `label` comes to be as `condition` says, after something changed.
    private func shows(
        _ label: String, in view: HostedView, _ condition: (AccessibilityElement) -> Bool
    ) async throws -> Bool {
        func isMet(_ found: [AccessibilityElement]) -> Bool { found.contains { $0.label == label && condition($0) } }
        return isMet(try await view.elements(until: isMet))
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
        #expect(try await shows(title, in: view) { $0.isSelected })
    }

    @Test func theSwitchKeepsTheDisplayOnToo() async throws {
        let harness = try Harness()
        harness.model.turnOn(.oneHour)
        let view = HostedView(harness.monitor.detailView)
        let toggle = try await element("Keep the display on too", in: view)
        toggle.press()
        #expect(harness.preferences.keepsDisplayOn)
        #expect(harness.sleep.heldKinds == [.display])
        #expect(try await shows("Keep the display on too", in: view) { $0.text == "1" })
    }

    @Test func turnOffTurnsItOffAndIsDisabledThen() async throws {
        let harness = try Harness()
        harness.model.turnOn(.oneHour)
        let view = HostedView(harness.monitor.detailView)
        #expect(try await element("Turn Off", in: view).isEnabled)
        try await element("Turn Off", in: view).press()
        #expect(!harness.model.isOn)
        #expect(try await shows("Turn Off", in: view) { !$0.isEnabled })
    }

    /// One text, so a language can put its word for "left" before the time.
    @Test func combinedShowsTheTimeLeftAsOneText() async throws {
        let harness = try Harness()
        #expect(KeepAwakeText.header(harness.model) == "Off")
        harness.model.turnOn(.oneHour)
        #expect(KeepAwakeText.header(harness.model) == "1:00 left")
        var headline: DropdownHeadline?
        let view = HostedView(
            harness.monitor.detailView.onPreferenceChange(DropdownHeadlineKey.self) { headline = $0 })
        _ = try await view.elements()
        #expect(headline?.parts.map(\.text) == ["1:00 left"])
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
        #expect(try await shows("Keep Awake", in: view) { $0.role == "AXImage" && $0.text == "Off" })
        harness.model.turnOn(.untilTurnedOff)
        #expect(try await shows("Keep Awake", in: view) { $0.role == "AXImage" && $0.text == "On" })
    }

    /// The ring draws the unit on a line of its own under the number; "On" and "Off" stand alone.
    @Test(arguments: [(KeepAwakeDuration.twoHours, 2), (.fiveHours, 2), (.untilTurnedOff, 1)])
    func theRingDrawsTheUnitUnderTheNumber(duration: KeepAwakeDuration, lines: Int) throws {
        let harness = try Harness()
        harness.model.turnOn(duration)
        let image = try #require(ViewRenderer.image(of: harness.monitor.detailView, width: 320, isDark: false))
        #expect(try linesInTheRing(image) == lines)
    }

    /// How many lines of text stand inside the ring, found by its orange.
    private func linesInTheRing(_ image: NSBitmapImageRep) throws -> Int {
        var (left, right, top, bottom) = (image.pixelsWide, 0, image.pixelsHigh, 0)
        for x in 0..<image.pixelsWide {
            for y in 0..<image.pixelsHigh {
                guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.9,
                    color.redComponent > 0.8, (0.4..<0.75).contains(color.greenComponent), color.blueComponent < 0.4
                else { continue }
                (left, right) = (min(left, x), max(right, x))
                (top, bottom) = (min(top, y), max(bottom, y))
            }
        }
        try #require(left < right && top < bottom, "no ring")
        // The middle of the hole, clear of the ring itself.
        let inset = (right - left) / 4
        var lines = 0
        var wasInk = false
        for y in (top + inset)...(bottom - inset) {
            let isInk = ((left + inset)...(right - inset)).contains { x in
                // Visible and grey: the ring's orange has its red high.
                guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                return color.alphaComponent > 0.3 && color.redComponent < 0.75
            }
            if isInk, !wasInk { lines += 1 }
            wasInk = isInk
        }
        return lines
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
