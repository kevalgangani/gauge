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

    /// What stands in the middle of the ring: a number over its unit, or a word alone.
    struct Reading: Equatable {
        let value: String
        let unit: String?
    }

    /// The minutes left under an hour, then hours, as "4:40" or on the full hour "5"; else
    /// "On" or "Off".
    static func reading(_ model: KeepAwakeModel) -> Reading {
        guard let left = model.timeLeft else { return Reading(value: KeepAwakeText.value(model), unit: nil) }
        let minutes = Int(left.components.seconds / 60)
        guard minutes >= 60 else {
            return Reading(value: minutes.formatted(), unit: String(localized: "min", bundle: .module))
        }
        let isFullHour = minutes.isMultiple(of: 60)
        // Two strings, as the catalog allows no plural that leaves its number out.
        let isOneHour = minutes == 60
        return Reading(
            value: isFullHour ? (minutes / 60).formatted() : KeepAwakeText.time(left),
            unit: isOneHour ? String(localized: "hour", bundle: .module) : String(localized: "hours", bundle: .module))
    }

    /// What VoiceOver reads for the ring: the time left in words.
    static func spokenValue(_ model: KeepAwakeModel) -> String {
        model.timeLeft.map { $0.formatted(.units(allowed: [.hours, .minutes], width: .wide)) }
            ?? KeepAwakeText.value(model)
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
