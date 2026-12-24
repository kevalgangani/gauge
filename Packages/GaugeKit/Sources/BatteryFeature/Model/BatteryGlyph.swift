import Foundation

/// How the battery is drawn: how full it looks, and a bolt while charging or a plug while plugged in
/// but not charging.
struct BatteryGlyph: Equatable, Sendable {
    /// What is drawn over the battery.
    enum Overlay: Equatable, Sendable {
        /// Nothing: running on battery power.
        case none
        /// A bolt: on external power and charging.
        case bolt
        /// A plug: on external power but not charging (held at a limit, on hold, or full).
        case plug

        /// The overlay's SF Symbol, or `nil` for none.
        var symbolName: String? {
            switch self {
            case .none: nil
            case .bolt: "bolt.fill"
            case .plug: "powerplug.fill"
            }
        }
    }

    /// How full the battery looks.
    enum Level: Equatable, Sendable { case low, half, full }

    let level: Level
    let overlay: Overlay

    /// The glyph for a battery at `level` (0...1). It looks full from 62.5% up, half from 37.5%, else
    /// low. Charging wins over plugged in; off external power there is no overlay.
    static func `for`(level: Double, isOnACPower: Bool, isCharging: Bool) -> BatteryGlyph {
        BatteryGlyph(
            level: level >= 0.625 ? .full : level >= 0.375 ? .half : .low,
            overlay: isCharging ? .bolt : isOnACPower ? .plug : .none)
    }

    /// The Gauge line icon the menu bar shows: the charging or plugged-in battery on external
    /// power, else one as full as the battery.
    var symbolName: String {
        switch overlay {
        case .bolt: "gauge.battery.charging"
        case .plug: "gauge.battery.plugged"
        case .none:
            switch level {
            case .full: "gauge.battery.full"
            case .half: "gauge.battery.half"
            case .low: "gauge.battery.low"
            }
        }
    }

    /// What VoiceOver reads after the charge: "charging", "plugged in", or `nil` on battery.
    var spokenStatus: String? {
        switch overlay {
        case .none: nil
        case .bolt: String(localized: "charging", bundle: .module)
        case .plug: String(localized: "plugged in", bundle: .module)
        }
    }
}
