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
        static let showsInMenuBar = "copyText.showsInMenuBar"
        static let keepsRecent = "copyText.keepsRecent"
        static let mixedScripts = "copyText.mixedScripts"
    }

    /// Whether the tool is on.
    var isEnabled: Bool { didSet { defaults.set(isEnabled, forKey: Key.enabled) } }
    /// Whether the lines of a paragraph become one.
    var joinsLines: Bool { didSet { defaults.set(joinsLines, forKey: Key.joinsLines) } }
    /// Whether the screen says what was copied.
    var showsNotice: Bool { didSet { defaults.set(showsNotice, forKey: Key.showsNotice) } }
    /// Whether its icon is in the menu bar.
    var showsInMenuBar: Bool { didSet { defaults.set(showsInMenuBar, forKey: Key.showsInMenuBar) } }
    /// Whether the menu lists the texts copied last. Turned off, it forgets them.
    var keepsRecent: Bool {
        didSet {
            defaults.set(keepsRecent, forKey: Key.keepsRecent)
            if !keepsRecent { recent = [] }
        }
    }
    /// The scripts whose words are looked for in English lines.
    var mixedScripts: [MixedScript] {
        didSet { defaults.set(mixedScripts.map(\.rawValue), forKey: Key.mixedScripts) }
    }
    /// The texts copied last, newest first. Never saved, as they can be private: they go when Gauge quits.
    var recent: [String] = []

    /// How many texts are kept.
    static let recentLimit = 5

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, preferredLanguages: [String] = Locale.preferredLanguages) {
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Key.enabled) as? Bool ?? false
        joinsLines = defaults.object(forKey: Key.joinsLines) as? Bool ?? false
        showsNotice = defaults.object(forKey: Key.showsNotice) as? Bool ?? true
        showsInMenuBar = defaults.object(forKey: Key.showsInMenuBar) as? Bool ?? true
        keepsRecent = defaults.object(forKey: Key.keepsRecent) as? Bool ?? false
        mixedScripts =
            defaults.stringArray(forKey: Key.mixedScripts)?.compactMap(MixedScript.init)
            ?? MixedScript.standard(preferredLanguages: preferredLanguages)
    }

    /// Whether the words of `script` are looked for in English lines.
    subscript(looksFor script: MixedScript) -> Bool {
        get { mixedScripts.contains(script) }
        set { mixedScripts = MixedScript.allCases.filter { $0 == script ? newValue : mixedScripts.contains($0) } }
    }

    /// Puts `text` at the top of the recent ones, if they are kept.
    func remember(_ text: String) {
        guard keepsRecent else { return }
        recent = Array(([text] + recent.filter { $0 != text }).prefix(Self.recentLimit))
    }
}
