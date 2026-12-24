import Foundation

/// What is drawn on the battery: a bolt while charging, or a plug while plugged in but not charging.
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

    let overlay: Overlay

    /// The glyph for a power state. Charging wins over plugged in; off external power there is no
    /// overlay.
    static func `for`(isOnACPower: Bool, isCharging: Bool) -> BatteryGlyph {
        BatteryGlyph(overlay: isCharging ? .bolt : isOnACPower ? .plug : .none)
    }

    /// The Gauge icon the menu bar shows, which is drawn as full as the battery.
    var symbolName: String {
        switch overlay {
        case .bolt: "gauge.battery.charging"
        case .plug: "gauge.battery.plugged"
        case .none: "gauge.battery.full"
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
