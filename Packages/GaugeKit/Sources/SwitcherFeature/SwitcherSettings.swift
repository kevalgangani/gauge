import Foundation
import HotkeyKit
import Observation

/// The App Switcher's settings, saved in `UserDefaults` as soon as they change.
///
/// The keys and values are listed in docs/ARCHITECTURE.md and never change once shipped. A
/// value of the wrong type, or a word that isn't one of the choices, reads as if it were absent.
@MainActor
@Observable
final class SwitcherSettings {
    enum Key {
        static let enabled = "switcher.enabled"
        static let layout = "switcher.layout"
        static let allWindowsEnabled = "switcher.shortcut.allWindows.enabled"
        static let replacesSystemSwitcher = "switcher.replacesSystemSwitcher"
        static let appearanceDelay = "switcher.appearanceDelay"
        static let maximumColumns = "switcher.maximumColumns"
        static let previewSize = "switcher.previewSize"
        static let oneEntryPerApp = "switcher.oneEntryPerApp"
        static let ignoresHover = "switcher.ignoresHover"
        static let showsHints = "switcher.showsHints"
        static let minimalPreviews = "switcher.minimalPreviews"
        static let showsFullscreen = "switcher.showsFullscreen"
        static let minimizedPlacement = "switcher.minimizedPlacement"
        static let hiddenAppsLikeMinimized = "switcher.hiddenAppsLikeMinimized"
        static let windowlessApps = "switcher.windowlessApps"
        static let placement = "switcher.placement"
        static let currentDisplayOnly = "switcher.currentDisplayOnly"
        static let currentDesktopOnly = "switcher.currentDesktopOnly"
        static let appRules = "switcher.appRules"
        static let previewPausedApps = "switcher.previewPausedApps"

        static func shortcut(_ slot: ShortcutSlot) -> String { "switcher.shortcut.\(slot.rawValue)" }
    }

    /// The wait before the panel shows, in milliseconds. The default is long enough for a quick
    /// tap to end before it and short enough not to be noticed.
    static let appearanceDelays = 0...500
    static let standardAppearanceDelay = 100
    /// The most cards across the grid that can be asked for; 0 leaves it to the display.
    static let columnChoices = 2...10

    /// Whether the switcher is on.
    var isEnabled: Bool { didSet { save(isEnabled, Key.enabled) } }
    var layout: SwitcherLayout { didSet { save(layout.rawValue, Key.layout) } }
    /// The keys of each shortcut, whether in use or not.
    private(set) var shortcuts: [ShortcutSlot: SwitcherShortcut]
    /// Whether the shortcut for all windows works.
    var isAllWindowsEnabled: Bool { didSet { save(isAllWindowsEnabled, Key.allWindowsEnabled) } }
    /// Whether macOS's own shortcuts on the same keys are turned off.
    var replacesSystemSwitcher: Bool { didSet { save(replacesSystemSwitcher, Key.replacesSystemSwitcher) } }
    var appearanceDelay: Int { didSet { save(appearanceDelay, Key.appearanceDelay) } }
    var maximumColumns: Int { didSet { save(maximumColumns, Key.maximumColumns) } }
    var previewSize: PreviewSize { didSet { save(previewSize.rawValue, Key.previewSize) } }
    var oneEntryPerApp: Bool { didSet { save(oneEntryPerApp, Key.oneEntryPerApp) } }
    var ignoresHover: Bool { didSet { save(ignoresHover, Key.ignoresHover) } }
    /// Whether the row of icons has a line with the shortcuts that apply.
    var showsHints: Bool { didSet { save(showsHints, Key.showsHints) } }
    /// Whether the grid's cards are only pictures.
    var minimalPreviews: Bool { didSet { save(minimalPreviews, Key.minimalPreviews) } }
    var showsFullscreen: Bool { didSet { save(showsFullscreen, Key.showsFullscreen) } }
    var minimizedPlacement: MinimizedPlacement {
        didSet { save(minimizedPlacement.rawValue, Key.minimizedPlacement) }
    }
    var hiddenAppsLikeMinimized: Bool { didSet { save(hiddenAppsLikeMinimized, Key.hiddenAppsLikeMinimized) } }
    var windowlessApps: WindowlessApps { didSet { save(windowlessApps.rawValue, Key.windowlessApps) } }
    var placement: PanelPlacement { didSet { save(placement.rawValue, Key.placement) } }
    var currentDisplayOnly: Bool { didSet { save(currentDisplayOnly, Key.currentDisplayOnly) } }
    var currentDesktopOnly: Bool { didSet { save(currentDesktopOnly, Key.currentDesktopOnly) } }
    /// What the user wants for single apps, by bundle identifier.
    var appRules: [String: AppRule] { didSet { save(appRules.mapValues(\.rawValue), Key.appRules) } }
    /// Apps in front of which no pictures are taken, by bundle identifier.
    var previewPausedApps: [String] { didSet { save(previewPausedApps, Key.previewPausedApps) } }

    /// Called after a setting changed and was saved.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.stored(Key.enabled) ?? false
        layout = defaults.stored(Key.layout) ?? .previews
        shortcuts = Dictionary(
            uniqueKeysWithValues: ShortcutSlot.allCases.map { slot in
                let data = defaults.object(forKey: Key.shortcut(slot)) as? Data
                return (slot, data.flatMap(SwitcherShortcut.init(data:)) ?? slot.standard)
            })
        isAllWindowsEnabled = defaults.stored(Key.allWindowsEnabled) ?? false
        replacesSystemSwitcher = defaults.stored(Key.replacesSystemSwitcher) ?? true
        appearanceDelay =
            defaults.stored(Key.appearanceDelay, within: Self.appearanceDelays) ?? Self.standardAppearanceDelay
        let columns = defaults.stored(Key.maximumColumns, within: 0...Self.columnChoices.upperBound) ?? 0
        // One column would be no grid, so 1 reads as the fewest there can be.
        maximumColumns = columns == 0 ? 0 : max(columns, Self.columnChoices.lowerBound)
        previewSize = defaults.stored(Key.previewSize) ?? .normal
        oneEntryPerApp = defaults.stored(Key.oneEntryPerApp) ?? false
        ignoresHover = defaults.stored(Key.ignoresHover) ?? false
        showsHints = defaults.stored(Key.showsHints) ?? true
        minimalPreviews = defaults.stored(Key.minimalPreviews) ?? false
        showsFullscreen = defaults.stored(Key.showsFullscreen) ?? true
        minimizedPlacement = defaults.stored(Key.minimizedPlacement) ?? .normal
        hiddenAppsLikeMinimized = defaults.stored(Key.hiddenAppsLikeMinimized) ?? true
        windowlessApps = defaults.stored(Key.windowlessApps) ?? .finder
        placement = defaults.stored(Key.placement) ?? .pointer
        currentDisplayOnly = defaults.stored(Key.currentDisplayOnly) ?? false
        currentDesktopOnly = defaults.stored(Key.currentDesktopOnly) ?? false
        appRules = Self.rules(from: defaults.object(forKey: Key.appRules))
        previewPausedApps = Self.identifiers(from: defaults.object(forKey: Key.previewPausedApps))
    }

    // MARK: - Shortcuts

    /// The keys of `slot`, whether it is in use or not.
    func shortcut(_ slot: ShortcutSlot) -> SwitcherShortcut {
        shortcuts[slot] ?? slot.standard
    }

    /// The shortcut in use, other than `slot`, whose keys are `shortcut`. One that isn't in use
    /// keeps its keys from no other: nobody could tell why they were refused.
    func owner(of shortcut: SwitcherShortcut, except slot: ShortcutSlot) -> ShortcutSlot? {
        let active = activeShortcuts
        return ShortcutSlot.allCases.first { $0 != slot && active[$0] == shortcut }
    }

    /// The keys of every list, in use or not, and with Shift added, which goes through it backwards.
    var hotkeys: [Hotkey] {
        ShortcutSlot.allCases.flatMap { slot in
            let shortcut = shortcut(slot)
            return [shortcut.modifiers, shortcut.modifiers.union(.shift)].map {
                Hotkey(carbonKeyCode: Int(shortcut.keyCode), carbonModifiers: $0.carbon)
            }
        }
    }

    /// Gives `slot` new keys. Refused, returning false, when another shortcut in use has them.
    @discardableResult
    func setShortcut(_ shortcut: SwitcherShortcut, for slot: ShortcutSlot) -> Bool {
        guard owner(of: shortcut, except: slot) == nil, let data = shortcut.data else { return false }
        shortcuts[slot] = shortcut
        save(data, Key.shortcut(slot))
        return true
    }

    /// The shortcuts that work now. The third has to be turned on and to have keys of its own.
    var activeShortcuts: [ShortcutSlot: SwitcherShortcut] {
        shortcuts.filter { $0.key != .allWindows || (isAllWindowsEnabled && allWindowsClash == nil) }
    }

    /// The shortcut that has the third one's keys as well, as it can when they were given to it
    /// while the third was off. It keeps them, and the third does nothing until it gets others.
    var allWindowsClash: ShortcutSlot? {
        ShortcutSlot.allCases.first { $0 != .allWindows && shortcut($0) == shortcut(.allWindows) }
    }

    // MARK: - What is listed

    /// Whether every running app is listed whatever ``windowlessApps`` says: with macOS's own
    /// ⌘Tab replaced, an app that isn't listed couldn't be switched to at all.
    var keepsEveryAppReachable: Bool {
        replacesSystemSwitcher && shortcut(.apps) == ShortcutSlot.apps.standard
    }

    var listOptions: ListOptions {
        ListOptions(
            oneEntryPerApp: oneEntryPerApp, showsFullscreen: showsFullscreen,
            minimizedPlacement: minimizedPlacement, hiddenAppsLikeMinimized: hiddenAppsLikeMinimized,
            windowlessApps: keepsEveryAppReachable ? .all : windowlessApps,
            keepsEveryAppReachable: keepsEveryAppReachable, currentDisplayOnly: currentDisplayOnly,
            currentDesktopOnly: currentDesktopOnly, appRules: appRules)
    }

    // MARK: - Reading and saving

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        onChange?()
    }

    private static func rules(from stored: Any?) -> [String: AppRule] {
        // Sorted, so the result is the same each time when two ids differ only by spaces.
        let entries = (stored as? [String: Any] ?? [:]).sorted { $0.key < $1.key }
        return entries.reduce(into: [:]) { rules, entry in
            guard let id = trimmed(entry.key), let rule = (entry.value as? String).flatMap(AppRule.init) else { return }
            rules[id] = rule
        }
    }

    private static func identifiers(from stored: Any?) -> [String] {
        (stored as? [String] ?? []).compactMap(trimmed).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private static func trimmed(_ id: String) -> String? {
        let id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? nil : id
    }
}

extension UserDefaults {
    /// The Boolean under `key`; nil for anything else, a number or a word included.
    fileprivate func stored(_ key: String) -> Bool? {
        guard let value = object(forKey: key) as? NSNumber, value.isBoolean else { return nil }
        return value.boolValue
    }

    /// The whole number under `key`, moved into `range`; nil for anything else.
    fileprivate func stored(_ key: String, within range: ClosedRange<Int>) -> Int? {
        guard let value = object(forKey: key) as? NSNumber, !value.isBoolean, let number = value as? Int else {
            return nil
        }
        return min(max(number, range.lowerBound), range.upperBound)
    }

    /// The choice whose raw value is the word under `key`; nil for an unknown word.
    fileprivate func stored<Choice: RawRepresentable<String>>(_ key: String) -> Choice? {
        (object(forKey: key) as? String).flatMap(Choice.init)
    }
}

extension NSNumber {
    /// Whether this is a Boolean: numbers and Booleans share this class, but not their Core
    /// Foundation type.
    fileprivate var isBoolean: Bool { CFGetTypeID(self) == CFBooleanGetTypeID() }
}
