import Foundation
import GaugeCore
import SwiftUI

/// Keep Awake's words and times.
enum KeepAwakeText {
    /// The time left as hours and minutes, "1:05". Always as wide, up to 9 hours.
    static func time(_ left: Duration, locale: Locale = .autoupdatingCurrent) -> String {
        left.formatted(.time(pattern: .hourMinute(padHourToLength: 1, roundSeconds: .up)).locale(locale))
    }

    /// The time left as VoiceOver reads it, "1 hour, 5 minutes left".
    static func spokenTime(_ left: Duration, locale: Locale = .autoupdatingCurrent) -> String {
        let time = left.formatted(.units(allowed: [.hours, .minutes], width: .wide).locale(locale))
        return timeLeft(time)
    }

    /// The menu bar item's value: the time left, "On" or "Off".
    @MainActor static func value(_ model: KeepAwakeModel) -> String {
        if let left = model.timeLeft { return time(left) }
        // Two calls: the compiler extracts no text from a choice between two literals.
        return model.isOn ? String(localized: "On", bundle: .module) : String(localized: "Off", bundle: .module)
    }

    /// The choice's row in the dropdown.
    static func title(_ duration: KeepAwakeDuration) -> LocalizedStringResource {
        switch duration {
        case .thirtyMinutes: LocalizedStringResource("30 Minutes", bundle: .keepAwakeFeature)
        case .oneHour: LocalizedStringResource("1 Hour", bundle: .keepAwakeFeature)
        case .twoHours: LocalizedStringResource("2 Hours", bundle: .keepAwakeFeature)
        case .fiveHours: LocalizedStringResource("5 Hours", bundle: .keepAwakeFeature)
        case .untilTurnedOff: LocalizedStringResource("Until I Turn It Off", bundle: .keepAwakeFeature)
        }
    }

    /// What Combined shows beside the module's name: "1:05 left" as one text, so each language
    /// places its own word, else "On" or "Off".
    @MainActor static func header(_ model: KeepAwakeModel) -> String {
        guard let left = model.timeLeft else { return value(model) }
        return timeLeft(time(left))
    }

    /// The one text around a time left, however the time is written.
    private static func timeLeft(_ time: String) -> String {
        String(localized: "\(time) left", bundle: .module)
    }

    /// Why it's off although it was turned on.
    static func notice(_ notice: KeepAwakeNotice) -> String {
        switch notice {
        case .stoppedForBattery(let percent):
            String(localized: "Turned off because the battery is at \(percentText(percent)).", bundle: .module)
        case .batteryTooLow(let percent):
            String(
                localized:
                    "The battery is at \(percentText(percent)). Plug in the Mac, or change the limit in Settings.",
                bundle: .module)
        case .refused:
            String(localized: "macOS didn't let Gauge keep the Mac awake. Try again.", bundle: .module)
        }
    }

    /// Said wherever it matters: in the dropdown and in Settings of a Mac with a lid.
    static var lidNote: Text { Text("Closing the lid still puts the Mac to sleep.", bundle: .module) }

    /// The line below the battery limit's name, for example "10%, 20%, 30%, or never.".
    static var batteryLimitChoices: String {
        let percents = KeepAwakeBatteryLimit.allCases.filter { $0 != .never }.map { percentText($0.rawValue) }
        let never = String(localized: "never", bundle: .module)
        let listed = (percents + [never]).formatted(.list(type: .or, width: .narrow))
        return String(localized: "\(listed).", bundle: .module)
    }

    /// The limit's choice in Settings.
    static func title(_ limit: KeepAwakeBatteryLimit) -> String {
        limit == .never ? String(localized: "Never", bundle: .module) : percentText(limit.rawValue)
    }

    private static func percentText(_ percent: Int) -> String {
        Formatters.percent(Double(percent) / 100)
    }
}
