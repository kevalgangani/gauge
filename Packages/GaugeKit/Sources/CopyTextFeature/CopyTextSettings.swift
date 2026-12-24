import Foundation
import Observation

/// The settings of Copy Text, saved in `UserDefaults` as soon as they change.
@MainActor
@Observable
final class CopyTextSettings {
    enum Key {
        static let enabled = "copyText.enabled"
        static let joinsLines = "copyText.joinsLines"
        static let showsNotice = "copyText.showsNotice"
    }

    /// Whether the tool is on.
    var isEnabled: Bool { didSet { defaults.set(isEnabled, forKey: Key.enabled) } }
    /// Whether the lines of a paragraph become one.
    var joinsLines: Bool { didSet { defaults.set(joinsLines, forKey: Key.joinsLines) } }
    /// Whether the screen says what was copied.
    var showsNotice: Bool { didSet { defaults.set(showsNotice, forKey: Key.showsNotice) } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Key.enabled) as? Bool ?? false
        joinsLines = defaults.object(forKey: Key.joinsLines) as? Bool ?? false
        showsNotice = defaults.object(forKey: Key.showsNotice) as? Bool ?? true
    }
}
