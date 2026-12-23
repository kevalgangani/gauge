import GaugeUI
import SwiftUI

/// What the dropdown's ring shows.
@MainActor
enum KeepAwakeRing {
    /// Keep Awake's colour in its dropdown.
    static let color = Color.orange

    /// The share of the chosen time that is left; full until turned off, nothing while off.
    static func parts(_ model: KeepAwakeModel) -> [RingPart] {
        guard let duration = model.duration else { return [] }
        guard let length = duration.length, let left = model.ringTimeLeft else {
            return [RingPart(fraction: 1, color: color)]
        }
        return [RingPart(fraction: left / length, color: color)]
    }

    /// In the middle of the ring: the minutes left, hours and minutes from an hour on, else
    /// "On" or "Off".
    static func value(_ model: KeepAwakeModel) -> String {
        guard let left = model.timeLeft, left < .seconds(60 * 60) else { return KeepAwakeText.value(model) }
        return left.formatted(.units(allowed: [.minutes], width: .abbreviated))
    }

    /// What VoiceOver reads for the ring: the time left in words.
    static func spokenValue(_ model: KeepAwakeModel) -> String {
        model.timeLeft.map { KeepAwakeText.spokenTime($0) } ?? KeepAwakeText.value(model)
    }

    /// The line under the ring: when it ends; `nil` while off.
    static func caption(
        _ model: KeepAwakeModel, locale: Locale = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent
    ) -> String? {
        guard model.isOn else { return nil }
        guard let end = model.endDate else { return String(localized: "Awake until you turn it off", bundle: .module) }
        var format = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        format.timeZone = timeZone
        return String(localized: "Awake until \(end.formatted(format))", bundle: .module)
    }
}
