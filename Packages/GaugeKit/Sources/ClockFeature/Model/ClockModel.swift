import Foundation
import Observation

/// Where the clock is: its time zone, calendar and language. Tests fix them; the app's follow
/// the system.
struct ClockPlace {
    var timeZone: TimeZone = .autoupdatingCurrent
    var calendar: Calendar = .autoupdatingCurrent
    var locale: Locale = .autoupdatingCurrent
}

/// The time the clock shows.
@MainActor
@Observable
final class ClockModel {
    /// The time of the last tick; `nil` while nothing ticks.
    var tickedAt: Date?

    /// The month the calendar shows.
    var month = MonthNavigation()

    @ObservationIgnored private let currentTime: @MainActor () -> Date

    init(currentTime: @escaping @MainActor () -> Date) {
        self.currentTime = currentTime
    }

    /// The time to show: the last tick's, or the current time while nothing ticks.
    var now: Date { tickedAt ?? currentTime() }
}
