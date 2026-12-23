import Foundation
import Testing

@testable import Gauge

/// Pins the "Last checked …" line with a fixed clock, calendar and locale.
struct UpdateStatusFormatterTests {
    private static let utc = TimeZone(identifier: "UTC") ?? .gmt

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }

    private static func date(_ iso: String) -> Date {
        let parsed = try? Date.ISO8601FormatStyle().parse(iso)
        guard let parsed else { preconditionFailure("bad fixture date \(iso)") }
        return parsed
    }

    private func line(lastChecked: String?) -> String {
        UpdateStatusFormatter.lastChecked(
            lastChecked.map(Self.date),
            now: Self.date("2026-12-07T10:00:00Z"),
            calendar: Self.calendar,
            locale: Locale(identifier: "en_GB"))
    }

    @Test func checkedToday() {
        #expect(line(lastChecked: "2026-12-07T09:12:00Z") == "Last checked today at 09:12")
    }

    @Test func checkedYesterday() {
        #expect(line(lastChecked: "2026-12-06T18:40:00Z") == "Last checked yesterday at 18:40")
    }

    @Test func checkedEarlier() {
        #expect(line(lastChecked: "2026-12-01T09:12:00Z") == "Last checked on 1 Dec 2026 at 09:12")
    }

    @Test func neverChecked() {
        #expect(line(lastChecked: nil) == "Never checked for updates")
    }

    /// Just after midnight UTC, a check late the previous evening is "yesterday".
    @Test func yesterdayAcrossMidnight() {
        let text = UpdateStatusFormatter.lastChecked(
            Self.date("2026-12-06T23:59:00Z"),
            now: Self.date("2026-12-07T00:01:00Z"),
            calendar: Self.calendar,
            locale: Locale(identifier: "en_GB"))
        #expect(text == "Last checked yesterday at 23:59")
    }
}
