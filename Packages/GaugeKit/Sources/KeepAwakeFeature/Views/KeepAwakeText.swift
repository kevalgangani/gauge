import Foundation
import GaugeCore

/// Keep Awake's words and times.
enum KeepAwakeText {
    /// The time left as hours and minutes, "1:05". Always as wide, up to 9 hours.
    static func time(_ left: Duration, locale: Locale = .autoupdatingCurrent) -> String {
        left.formatted(.time(pattern: .hourMinute(padHourToLength: 1, roundSeconds: .up)).locale(locale))
    }

    /// The time left as VoiceOver reads it, "1 hour, 5 minutes left".
    static func spokenTime(_ left: Duration, locale: Locale = .autoupdatingCurrent) -> String {
        let time = left.formatted(.units(allowed: [.hours, .minutes], width: .wide).locale(locale))
        return String(localized: "\(time) left", bundle: .module)
    }

    /// The menu bar item's and the header's value: the time left, "On" or "Off".
    @MainActor static func value(_ model: KeepAwakeModel) -> String {
        if let left = model.timeLeft { return time(left) }
        return String(localized: model.isOn ? "On" : "Off", bundle: .module)
    }

    /// The choice's row in the dropdown.
    static func title(_ duration: KeepAwakeDuration) -> LocalizedStringResource {
        switch duration {
        case .thirtyMinutes: LocalizedStringResource("For 30 minutes", bundle: .keepAwakeFeature)
        case .oneHour: LocalizedStringResource("For 1 hour", bundle: .keepAwakeFeature)
        case .twoHours: LocalizedStringResource("For 2 hours", bundle: .keepAwakeFeature)
        case .fiveHours: LocalizedStringResource("For 5 hours", bundle: .keepAwakeFeature)
        case .untilTurnedOff: LocalizedStringResource("Until turned off", bundle: .keepAwakeFeature)
        }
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

    /// The limit's choice in Settings.
    static func title(_ limit: KeepAwakeBatteryLimit) -> String {
        limit == .never ? String(localized: "Never", bundle: .module) : percentText(limit.rawValue)
    }

    private static func percentText(_ percent: Int) -> String {
        Formatters.percent(Double(percent) / 100)
    }
}
