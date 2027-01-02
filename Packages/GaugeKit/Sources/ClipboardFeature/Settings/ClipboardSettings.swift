import Foundation
import Observation

/// What goes between several items that are pasted as one text.
enum Separator: String, CaseIterable, Sendable {
    case newLine, space, comma, nothing
}

/// How long an item is kept.
enum KeepTime: String, CaseIterable, Sendable {
    case day, week, month, quarter, forever

    /// The time in seconds; nil for an item that never gets too old.
    var seconds: TimeInterval? {
        let days: Double? =
            switch self {
            case .day: 1
            case .week: 7
            case .month: 30
            case .quarter: 90
            case .forever: nil
            }
        return days.map { $0 * 24 * 60 * 60 }
    }
}

/// How much room the history may take, in megabytes of a million bytes, as Finder counts them.
enum SizeLimit: Int, CaseIterable, Sendable {
    case mb250 = 250
    case mb500 = 500
    case gb1 = 1000
    case gb5 = 5000

    /// The limit in bytes.
    var bytes: Int { rawValue * 1_000_000 }
}

/// What happens to a text that looks like a password, a key or a card number.
enum SecretHandling: String, CaseIterable, Sendable {
    /// It is saved, and shown only when asked for.
    case hide
    /// It isn't saved.
    case skip
    /// It is saved like any other text.
    case save
}

/// The settings of Clipboard, saved in `UserDefaults` as soon as they change.
@MainActor
@Observable
final class ClipboardSettings {
    enum Key {
        static let enabled = "clipboard.enabled"
        static let opensAtEdge = "clipboard.opensAtEdge"
        static let showsInMenuBar = "clipboard.showsInMenuBar"
        static let pastes = "clipboard.pastes"
        static let plainText = "clipboard.plainText"
        static let separator = "clipboard.separator"
        static let playsSound = "clipboard.playsSound"
        static let keepsFor = "clipboard.keepsFor"
        static let sizeLimit = "clipboard.sizeLimit"
        static let readsImages = "clipboard.readsImages"
        static let linkPreviews = "clipboard.linkPreviews"
        static let removesTracking = "clipboard.removesTracking"
        static let skipsPrivate = "clipboard.skipsPrivate"
        static let savesOtherDevices = "clipboard.savesOtherDevices"
        static let secrets = "clipboard.secrets"
        static let hidesFromCapture = "clipboard.hidesFromCapture"
        static let skippedApps = "clipboard.skippedApps"
        static let skippedWords = "clipboard.skippedWords"
        static let owesPreviewDeletion = "clipboard.owesPreviewDeletion"
    }

    /// Whether the tool is on.
    var isEnabled: Bool { didSet { defaults.set(isEnabled, forKey: Key.enabled) } }
    /// Whether the history opens when the pointer rests at the edge of the screen.
    var opensAtEdge: Bool { didSet { defaults.set(opensAtEdge, forKey: Key.opensAtEdge) } }
    /// Whether its icon is in the menu bar.
    var showsInMenuBar: Bool { didSet { defaults.set(showsInMenuBar, forKey: Key.showsInMenuBar) } }
    /// Whether a chosen item is pasted into the app in use, and not only copied.
    var pastes: Bool { didSet { defaults.set(pastes, forKey: Key.pastes) } }
    /// Whether texts are always pasted without their formatting.
    var plainText: Bool { didSet { defaults.set(plainText, forKey: Key.plainText) } }
    /// What goes between several items pasted at once.
    var separator: Separator { didSet { defaults.set(separator.rawValue, forKey: Key.separator) } }
    /// Whether a sound plays when something is copied.
    var playsSound: Bool { didSet { defaults.set(playsSound, forKey: Key.playsSound) } }
    /// How long items are kept.
    var keepsFor: KeepTime { didSet { defaults.set(keepsFor.rawValue, forKey: Key.keepsFor) } }
    /// How much room they may take.
    var sizeLimit: SizeLimit { didSet { defaults.set(sizeLimit.rawValue, forKey: Key.sizeLimit) } }
    /// Whether the text in images can be searched.
    var readsImages: Bool { didSet { defaults.set(readsImages, forKey: Key.readsImages) } }
    /// Whether links are shown with a preview, which takes requests to their sites.
    var linkPreviews: Bool { didSet { defaults.set(linkPreviews, forKey: Key.linkPreviews) } }
    /// Whether links lose the parts that only track who opens them.
    var removesTracking: Bool { didSet { defaults.set(removesTracking, forKey: Key.removesTracking) } }
    /// Whether what an app marks as private, such as a password, isn't saved.
    var skipsPrivate: Bool { didSet { defaults.set(skipsPrivate, forKey: Key.skipsPrivate) } }
    /// Whether what was copied on another device, and reaches this Mac's clipboard, is saved.
    var savesOtherDevices: Bool { didSet { defaults.set(savesOtherDevices, forKey: Key.savesOtherDevices) } }
    /// What happens to texts that look like a secret.
    var secrets: SecretHandling { didSet { defaults.set(secrets.rawValue, forKey: Key.secrets) } }
    /// Whether the history is left out of screen sharing and screenshots.
    var hidesFromCapture: Bool { didSet { defaults.set(hidesFromCapture, forKey: Key.hidesFromCapture) } }
    /// The bundle ids of the apps from which nothing is saved.
    var skippedApps: [String] { didSet { defaults.set(skippedApps, forKey: Key.skippedApps) } }
    /// The words that keep a text from being saved.
    var skippedWords: [String] { didSet { defaults.set(skippedWords, forKey: Key.skippedWords) } }

    /// Whether previews were turned off and the old ones are still to be deleted. It isn't a setting, but it is saved
    /// here and not in the store: what keeps that from deleting them would keep it from noting this too.
    var owesPreviewDeletion: Bool {
        get { defaults.bool(forKey: Key.owesPreviewDeletion) }
        set {
            if newValue {
                defaults.set(true, forKey: Key.owesPreviewDeletion)
            } else {
                defaults.removeObject(forKey: Key.owesPreviewDeletion)
            }
        }
    }

    /// The apps from which nothing is saved until the user changes the list: those that keep passwords.
    static let firstSkippedApps = ["com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password"]

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func flag(_ key: String, _ standard: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? standard }
        func choice<Choice: RawRepresentable>(_ key: String, _ standard: Choice) -> Choice {
            (defaults.object(forKey: key) as? Choice.RawValue).flatMap { Choice(rawValue: $0) } ?? standard
        }
        isEnabled = flag(Key.enabled, false)
        opensAtEdge = flag(Key.opensAtEdge, false)
        showsInMenuBar = flag(Key.showsInMenuBar, true)
        pastes = flag(Key.pastes, true)
        plainText = flag(Key.plainText, false)
        separator = choice(Key.separator, .newLine)
        playsSound = flag(Key.playsSound, false)
        keepsFor = choice(Key.keepsFor, .month)
        sizeLimit = choice(Key.sizeLimit, .mb500)
        readsImages = flag(Key.readsImages, true)
        linkPreviews = flag(Key.linkPreviews, false)
        removesTracking = flag(Key.removesTracking, true)
        skipsPrivate = flag(Key.skipsPrivate, true)
        savesOtherDevices = flag(Key.savesOtherDevices, false)
        secrets = choice(Key.secrets, .hide)
        hidesFromCapture = flag(Key.hidesFromCapture, true)
        skippedApps = defaults.stringArray(forKey: Key.skippedApps) ?? Self.firstSkippedApps
        skippedWords = defaults.stringArray(forKey: Key.skippedWords) ?? []
    }
}
