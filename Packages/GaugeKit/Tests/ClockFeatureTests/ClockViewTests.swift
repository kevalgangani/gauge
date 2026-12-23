import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import ClockFeature

/// macOS puts a narrow no-break space before "AM" and "PM".
private func plain(_ text: String) -> String { text.replacingOccurrences(of: "\u{202F}", with: " ") }

/// What VoiceOver reads of `view`, one string for each element that says something.
@MainActor private func spoken(_ view: some View) async throws -> [String] {
    try await HostedView(view).elements().compactMap { element in
        let words = [element.label, element.text].filter { !$0.isEmpty }.joined(separator: ", ")
        return words.isEmpty ? nil : plain(words)
    }
}

/// Pins what the dropdown draws and reads: each look and the world clocks.
@Suite @MainActor struct ClockViewTests {
    private let english = Locale(identifier: "en_US")

    private func day(
        _ hour: Int, _ minute: Int = 0, zone identifier: String = "America/Los_Angeles"
    ) throws -> LocalDay {
        let zone = try ClockFixtures.zone(identifier)
        return LocalDay(
            date: try ClockFixtures.date(2026, 12, 23, hour, minute, in: zone),
            calendar: ClockFixtures.calendar(zone), locale: english)
    }

    private func picture(_ view: some View, isDark: Bool = false) throws -> NSBitmapImageRep {
        try #require(ViewRenderer.image(of: view.frame(width: 292), width: 292, isDark: isDark))
    }

    /// The colour `x` points from the left and `y` from the top.
    private func color(_ image: NSBitmapImageRep, _ x: Double, _ y: Double) throws -> NSColor {
        let scale = Double(image.pixelsWide) / 292
        return try #require(image.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB))
    }

    // MARK: The top

    /// The middle of the ring's column, under the section's space above.
    private static let dial = CGPoint(x: 60, y: 52)

    /// A face is a filled disk; a ring has a hole.
    @Test(arguments: [(ClockOverviewStyle.face, true), (.ring, false)])
    func theChosenTopIsDrawn(style: ClockOverviewStyle, isFilled: Bool) throws {
        let image = try picture(ClockOverviewTile(today: day(12), style: style))
        let inside = try color(image, Self.dial.x, Self.dial.y + 20)
        #expect((inside.alphaComponent > 0.9) == isFilled)
    }

    @Test func theRingShowsTheShareOfTheDayThatHasPassed() throws {
        let image = try picture(ClockOverviewTile(today: day(6), style: .ring))
        // A quarter of the way round at 6 o'clock: full up to the right of the top, dim at the bottom.
        let passed = try color(image, Self.dial.x + 26.5, Self.dial.y - 26.5)
        let left = try color(image, Self.dial.x, Self.dial.y + 37.5)
        #expect(passed.alphaComponent > 0.9)
        #expect(left.alphaComponent < 0.5)
    }

    @Test(arguments: [(12, true), (23, false), (5, false), (7, true)])
    func theFaceIsLightByDayAndDarkByNight(hour: Int, isLight: Bool) throws {
        let image = try picture(ClockOverviewTile(today: day(hour), style: .face))
        let paper = try color(image, Self.dial.x, Self.dial.y + 20)
        #expect((paper.redComponent > 0.5) == isLight)
    }

    @Test(arguments: ClockOverviewStyle.allCases)
    func theTopReadsTheTimeWithItsPeriod(style: ClockOverviewStyle) async throws {
        let read = try await spoken(ClockOverviewTile(today: day(21, 41), style: style))
        #expect(read.filter { $0.hasPrefix("Time") } == ["Time, 9:41 PM"])
    }

    @Test(arguments: ClockOverviewStyle.allCases)
    func inCombinedTheTimeIsReadOnce(style: ClockOverviewStyle) async throws {
        let view = ClockOverviewTile(today: try day(21, 41), style: style).environment(\.isDropdownSummary, true)
        let read = try await spoken(view)
        #expect(read.filter { $0.contains("9:41") }.count == 1, "\(read)")
    }

    @Test func theWeekIsCountedAsTheUsersCalendarDoes() throws {
        let zone = try ClockFixtures.zone("America/Los_Angeles")
        // Week 1 in the United States, week 53 by ISO 8601.
        let newYear = LocalDay(
            date: try ClockFixtures.date(2027, 1, 1, 12, in: zone), calendar: ClockFixtures.calendar(zone),
            locale: english)
        #expect(newYear.week == "Week 1")
    }

    @Test func theFacesNumeralsFollowTheLocale() {
        #expect(ClockFaceView.numeral(3, locale: english) == "3")
        #expect(ClockFaceView.numeral(3, locale: Locale(identifier: "ar_EG")) == "٣")
    }

    // MARK: World clocks

    private func cityRows(_ cities: [String], from local: String, hour: Int = 12) throws -> [ClockRow] {
        let store = TestDefaults()
        defer { store.cleanUp() }
        let preferences = ClockPreferences(defaults: store.defaults)
        preferences.cities = cities
        let zone = try ClockFixtures.zone(local)
        let place = ClockPlace(timeZone: zone, calendar: ClockFixtures.calendar(zone), locale: english)
        return ClockRow.rows(
            at: try ClockFixtures.date(2026, 12, 23, hour, in: zone), preferences: preferences, place: place)
    }

    /// From India, where every difference has a half or a quarter hour.
    @Test func differencesAreWrittenShortWithTheDayApart() throws {
        let cities = ["America/New_York", "Asia/Kathmandu", "Pacific/Auckland"]
        let rows = try cityRows(cities, from: "Asia/Kolkata", hour: 2)
        #expect(rows.map(\.offset) == ["-10:30 hr", "+0:15 hr", "+7:30 hr"])
        #expect(rows.map(\.dayLine) == ["Yesterday", nil, nil])
        #expect(rows.map(\.detail) == ["-10:30 hr, yesterday", "+0:15 hr", "+7:30 hr"])
        let late = try cityRows(["Pacific/Auckland"], from: "Asia/Kolkata", hour: 20)
        #expect(late.map(\.dayLine) == ["Tomorrow"])
        #expect(try cityRows(["Pacific/Chatham"], from: "Asia/Kolkata").map(\.offset) == ["+8:15 hr"])
    }

    @Test func voiceOverHearsTheDifferenceInWords() throws {
        let rows = try cityRows(["America/New_York", "Asia/Tokyo"], from: "Asia/Kolkata", hour: 2)
        #expect(
            rows.map { plain($0.spoken) } == [
                "New York, 3:30 PM, 10 hours, 30 minutes behind, yesterday, day",
                "Tokyo, 5:30 AM, 3 hours, 30 minutes ahead, night",
            ])
    }

    @Test func aCityInTheLocalZoneSaysSameTime() throws {
        let row = try #require(try cityRows(["America/Tijuana"], from: "America/Los_Angeles").first)
        #expect(row.detail == "Same time")
        #expect(plain(row.spoken) == "Tijuana, 12:00 PM, same time, day")
    }

    /// Nepal is 5 hours 45 minutes ahead: its day starts at 1:15 GMT.
    @Test func dayAndNightChangeOnTheQuarterHour() throws {
        let row = try #require(try cityRows(["Asia/Kathmandu"], from: "GMT").first)
        let starts: [Double] = row.segments.map(\.start)
        let expected: [Double] = [0, 1.25 / 24, 13.25 / 24]
        #expect(starts == expected)
    }

    private func cities(_ style: ClockCityStyle, dayShare hour: Int = 12) throws -> WorldClocksTile {
        WorldClocksTile(
            rows: try cityRows(["Asia/Tokyo", "Europe/London"], from: "America/Los_Angeles"), today: try day(hour),
            style: style)
    }

    @Test func barsStandUnderOneAnotherAndFacesSideBySide() async throws {
        for style in ClockCityStyle.allCases {
            let elements = try await HostedView(cities(style), width: 292).elements()
            let frames = try ["Tokyo", "London"].map { name in
                try #require(elements.first { $0.label.hasPrefix(name) }, "\(name)").frame
            }
            let (first, second): (CGRect, CGRect) = (frames[0], frames[1])
            let isUnder: Bool = abs(first.minX - second.minX) < 1
            let isBeside: Bool = abs(first.maxY - second.maxY) < 1
            #expect(isUnder == (style == .bars))
            #expect(isBeside == (style == .faces))
        }
    }

    /// Tokyo at noon in Los Angeles is asleep; at 1 in the morning there it is evening.
    @Test(arguments: [(1, true), (12, false)])
    func aCitysFaceIsLightByItsDay(hour: Int, isLight: Bool) throws {
        let tile = WorldClocksTile(
            rows: try cityRows(["Asia/Tokyo"], from: "America/Los_Angeles", hour: hour), today: try day(hour),
            style: .faces)
        let image = try picture(tile)
        var paper = 0
        for x in stride(from: 0, to: image.pixelsWide, by: 2) {
            for y in stride(from: 0, to: image.pixelsHigh, by: 2) {
                let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
                if let color, color.alphaComponent > 0.9, color.redComponent > 0.9, color.blueComponent > 0.9 {
                    paper += 1
                }
            }
        }
        #expect((paper > 200) == isLight, "\(paper)")
    }

    /// The columns of a bar that are drawn in the label colour: the mark at now.
    private func mark(_ image: NSBitmapImageRep) throws -> [Double] {
        try (0..<292).filter { x in
            let color = try color(image, Double(x), 1)
            return color.alphaComponent > 0.6 && color.redComponent < 0.2 && color.blueComponent < 0.2
        }.map(Double.init)
    }

    @Test(arguments: [0.25, 0.5, 0.75])
    func theMarkStandsAtNow(share: Double) throws {
        let columns = try mark(picture(DayNightBar(segments: [], dayShare: share)))
        let first = try #require(columns.first)
        let off: Double = abs(first + 1.5 - share * 292)
        #expect(off <= 2)
    }

    @Test func theBarsFollowTheTimeOfDay() throws {
        let morning = try picture(cities(.bars, dayShare: 6)).representation(using: .png, properties: [:])
        let evening = try picture(cities(.bars, dayShare: 18)).representation(using: .png, properties: [:])
        #expect(morning != evening)
    }

    /// Told apart without colour: the night part is thinner than the day part.
    @Test(arguments: [false, true])
    func theNightPartIsThinner(isDark: Bool) throws {
        let bar = DayNightBar(
            segments: [DaySegment(isDay: true, start: 0, end: 0.5), DaySegment(isDay: false, start: 0.5, end: 1)],
            dayShare: 0.95)
        let image = try picture(bar, isDark: isDark)
        func thickness(_ x: Double) throws -> Int {
            (0..<image.pixelsHigh).filter { y in
                (image.colorAt(x: Int(x * Double(image.pixelsWide) / 292), y: y)?.alphaComponent ?? 0) > 0.1
            }.count
        }
        #expect(try thickness(73) > thickness(219))
    }

    @Test func theBarsRunFromTheRightWhereTextDoes() throws {
        let bar = DayNightBar(segments: [], dayShare: 0.25)
        let columns = try mark(picture(bar.environment(\.layoutDirection, .rightToLeft)))
        let first: Double = try #require(columns.first)
        let off: Double = abs(first + 1.5 - 219)
        #expect(off <= 2)
    }

    @Test(arguments: [false, true])
    func dayAndNightAreStrongerWithIncreaseContrast(isDark: Bool) throws {
        let bar = DayNightBar(
            segments: [DaySegment(isDay: true, start: 0, end: 0.5), DaySegment(isDay: false, start: 0.5, end: 1)],
            dayShare: 0.95)
        func alphas(_ contrast: ColorSchemeContrast) throws -> [CGFloat] {
            // The only way to set it: the public value is read-only and follows the Mac's setting.
            let image = try picture(bar.environment(\._colorSchemeContrast, contrast), isDark: isDark)
            return try [73.0, 219].map { x in try color(image, x, 6.5).alphaComponent }
        }
        let standard = try alphas(.standard)
        let increased = try alphas(.increased)
        #expect(increased[0] > standard[0])
        #expect(increased[1] > standard[1] + 0.2)
    }

    // MARK: The whole dropdown

    @Test func worldClocksShowOnlyWithACity() async throws {
        for cities in [[], ["Asia/Tokyo"]] {
            let harness = try ClockHarness(cities: cities)
            defer { harness.store.cleanUp() }
            let read = try await spoken(harness.monitor.detailView)
            #expect(read.contains("World clocks") == !cities.isEmpty)
        }
    }

    @Test func bothLooksAreChosenWithPickers() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let rows = try #require(harness.monitor.settingsSections(in: .dropdown))
        let (window, root) = AccessibilityElement.host(rows)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(100))
        for label in ["Day Ring", "Clock Faces"] {
            let segment = try #require(root.first(.radioButton, label: label), "\(label)")
            inOwnRunLoop { segment.press() }
        }
        #expect(harness.preferences.overviewStyle == .ring)
        #expect(harness.preferences.cityStyle == .faces)
    }

    /// The second hand is in the overview: hidden, there is nothing to tick each second for.
    @Test func withTheOverviewHiddenItTicksOnlyEachMinute() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.monitor.dropdownCustomization?.setShown(false, sectionID: DropdownSection.overview.id)
        harness.monitor.detailDidOpen()
        #expect(harness.clock.pending.map(\.tolerance) == [0.5])
    }
}
