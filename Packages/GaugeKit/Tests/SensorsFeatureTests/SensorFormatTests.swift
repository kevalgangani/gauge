import Foundation
import GaugeCore
import SystemKit
import Testing

@testable import SensorsFeature

@Suite struct SensorFormatTests {
    private let locale = Locale(identifier: "en_US")

    /// The ring's text has no unit letter, and rounds as the menu bar and the rows do.
    @Test func degreesAreTheWholeNumberOfTheChosenUnit() {
        #expect(SensorFormat.degrees(celsius: 62.4, unit: .celsius, locale: locale) == "62°")
        #expect(SensorFormat.degrees(celsius: 62.4, unit: .fahrenheit, locale: locale) == "144°")
        #expect(SensorFormat.degrees(celsius: .nan, unit: .celsius, locale: locale) == "—")
    }

    /// One range when the fans share it, so it stands once beside the section's title.
    @Test func theFansRangeIsSaidOnceWhenTheyShareIt() {
        #expect(
            SensorFormat.sharedRange([fan(0, rpm: 1400), fan(1, rpm: 2000)], locale: locale) == "1,350 to 5,777 rpm")
        let other = FanReading(index: 1, rpm: 2000, minimumRPM: 1200, maximumRPM: 6000)
        #expect(SensorFormat.sharedRange([fan(0, rpm: 1400), other], locale: locale) == nil)
        #expect(SensorFormat.range(other, locale: locale) == "1,200 to 6,000 rpm")
        #expect(SensorFormat.sharedRange([], locale: locale) == nil)
    }

    @Test func rpmFormatsWholeNumbers() {
        #expect(SensorFormat.rpm(1340.28, locale: locale) == "1,340 rpm")
        #expect(SensorFormat.rpm(.nan, locale: locale) == "—")
    }
}
