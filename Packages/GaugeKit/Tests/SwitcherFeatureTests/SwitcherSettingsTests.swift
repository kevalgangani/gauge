import Carbon.HIToolbox
import Foundation
import HotkeyKit
import Testing

@testable import SwitcherFeature

@MainActor
struct SwitcherSettingsTests {
    private typealias Key = SwitcherSettings.Key

    private func settings(_ values: [String: Any] = [:]) -> SwitcherSettings { .stored(values) }

    @Test func absentSettingsHaveTheirDefaults() {
        let settings = settings()
        #expect(!settings.isEnabled && settings.layout == .previews && settings.previewSize == .normal)
        #expect(
            settings.shortcuts == [
                .apps: SwitcherShortcut(keyCode: 48, modifiers: .command),
                .windows: SwitcherShortcut(keyCode: 50, modifiers: .command),
                .allWindows: SwitcherShortcut(keyCode: 48, modifiers: .option),
            ])
        #expect(!settings.isAllWindowsEnabled && settings.replacesSystemSwitcher)
        #expect(settings.appearanceDelay == 100 && settings.maximumColumns == 0)
        #expect(!settings.oneEntryPerApp && !settings.ignoresHover)
        #expect(settings.showsHints && !settings.minimalPreviews && settings.showsFullscreen)
        #expect(settings.minimizedPlacement == .normal && settings.hiddenAppsLikeMinimized)
        #expect(settings.windowlessApps == .finder && settings.placement == .pointer)
        #expect(!settings.currentDisplayOnly && !settings.currentDesktopOnly)
        #expect(settings.appRules.isEmpty && settings.previewPausedApps.isEmpty)
    }

    /// With Shift they go through the list backwards, so those are the switcher's too. Also of a list that is off,
    /// as it can be turned on later.
    @Test func itTellsOfAllItsKeys() {
        let settings = settings()
        settings.setShortcut(SwitcherShortcut(keyCode: 9, modifiers: [.command, .shift]), for: .allWindows)
        #expect(
            Set(settings.hotkeys) == [
                Hotkey(carbonKeyCode: 48, carbonModifiers: cmdKey),
                Hotkey(carbonKeyCode: 48, carbonModifiers: cmdKey | shiftKey),
                Hotkey(carbonKeyCode: 50, carbonModifiers: cmdKey),
                Hotkey(carbonKeyCode: 50, carbonModifiers: cmdKey | shiftKey),
                Hotkey(carbonKeyCode: 9, carbonModifiers: cmdKey | shiftKey),
            ])
    }

    /// Written out, not taken from the code: a key that is misspelt there would work, and lose
    /// what people have chosen.
    @Test func everySettingIsSavedUnderItsKey() {
        let store = TestDefaults()
        let settings = SwitcherSettings(defaults: store.defaults)
        settings.isEnabled = true
        settings.layout = .icons
        for slot in ShortcutSlot.allCases {
            settings.setShortcut(SwitcherShortcut(keyCode: slot.standard.keyCode, modifiers: [.control]), for: slot)
        }
        settings.setShortcut(SwitcherShortcut(keyCode: 1, modifiers: .control), for: .allWindows)
        settings.isAllWindowsEnabled = true
        settings.replacesSystemSwitcher = false
        settings.appearanceDelay = 200
        settings.maximumColumns = 4
        settings.previewSize = .small
        settings.oneEntryPerApp = true
        settings.ignoresHover = true
        settings.showsHints = false
        settings.minimalPreviews = true
        settings.showsFullscreen = false
        settings.minimizedPlacement = .end
        settings.hiddenAppsLikeMinimized = false
        settings.windowlessApps = .all
        settings.placement = .menuBar
        settings.currentDisplayOnly = true
        settings.currentDesktopOnly = true
        settings.appRules = ["a.b": .never]
        settings.previewPausedApps = ["a.b"]
        let saved = store.defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("switcher.") }
        #expect(
            Set(saved) == [
                "switcher.enabled", "switcher.layout", "switcher.shortcut.apps", "switcher.shortcut.windows",
                "switcher.shortcut.allWindows", "switcher.shortcut.allWindows.enabled",
                "switcher.replacesSystemSwitcher", "switcher.appearanceDelay", "switcher.maximumColumns",
                "switcher.previewSize", "switcher.oneEntryPerApp", "switcher.ignoresHover", "switcher.showsHints",
                "switcher.minimalPreviews", "switcher.showsFullscreen", "switcher.minimizedPlacement",
                "switcher.hiddenAppsLikeMinimized", "switcher.windowlessApps", "switcher.placement",
                "switcher.currentDisplayOnly", "switcher.currentDesktopOnly", "switcher.appRules",
                "switcher.previewPausedApps",
            ])
        #expect(SystemShortcutKeeper.recordKey == "switcher.suppressedSystemShortcuts")
    }

    /// The other way round, with values as they are stored: each setting reads its own key.
    @Test func everySettingIsReadFromItsKey() {
        let settings = settings([
            "switcher.enabled": true, "switcher.layout": "simple",
            "switcher.shortcut.apps": Data(#"{"keyCode":1,"modifiers":1}"#.utf8),
            "switcher.shortcut.windows": Data(#"{"keyCode":2,"modifiers":2}"#.utf8),
            "switcher.shortcut.allWindows": Data(#"{"keyCode":3,"modifiers":4}"#.utf8),
            "switcher.shortcut.allWindows.enabled": true, "switcher.replacesSystemSwitcher": false,
            "switcher.appearanceDelay": 300, "switcher.maximumColumns": 5, "switcher.previewSize": "extraLarge",
            "switcher.oneEntryPerApp": true, "switcher.ignoresHover": true,
            "switcher.showsHints": false, "switcher.minimalPreviews": true, "switcher.showsFullscreen": false,
            "switcher.minimizedPlacement": "hidden", "switcher.hiddenAppsLikeMinimized": false,
            "switcher.windowlessApps": "none", "switcher.placement": "activeWindow",
            "switcher.currentDisplayOnly": true, "switcher.currentDesktopOnly": true,
            "switcher.appRules": ["a.b": "windowsOnly"], "switcher.previewPausedApps": ["c.d"],
        ])
        #expect(settings.isEnabled && settings.layout == .simple && settings.isAllWindowsEnabled)
        #expect(ShortcutSlot.allCases.map { settings.shortcut($0).keyCode } == [1, 2, 3])
        #expect(!settings.replacesSystemSwitcher && settings.appearanceDelay == 300 && settings.maximumColumns == 5)
        #expect(settings.previewSize == .extraLarge && settings.oneEntryPerApp)
        #expect(settings.ignoresHover && !settings.showsHints && settings.minimalPreviews && !settings.showsFullscreen)
        #expect(settings.minimizedPlacement == .hidden && !settings.hiddenAppsLikeMinimized)
        #expect(settings.windowlessApps == .none && settings.placement == .activeWindow)
        #expect(settings.currentDisplayOnly && settings.currentDesktopOnly)
        #expect(settings.appRules == ["a.b": .windowsOnly] && settings.previewPausedApps == ["c.d"])
    }

    /// Every switch.
    private struct Switch {
        let key: String
        let standard: Bool
        let path: ReferenceWritableKeyPath<SwitcherSettings, Bool>

        init(_ key: String, _ standard: Bool, _ path: ReferenceWritableKeyPath<SwitcherSettings, Bool>) {
            self.key = key
            self.standard = standard
            self.path = path
        }
    }

    private static let switches = [
        Switch(Key.enabled, false, \.isEnabled), Switch(Key.allWindowsEnabled, false, \.isAllWindowsEnabled),
        Switch(Key.replacesSystemSwitcher, true, \.replacesSystemSwitcher),
        Switch(Key.oneEntryPerApp, false, \.oneEntryPerApp),
        Switch(Key.ignoresHover, false, \.ignoresHover), Switch(Key.showsHints, true, \.showsHints),
        Switch(Key.minimalPreviews, false, \.minimalPreviews),
        Switch(Key.showsFullscreen, true, \.showsFullscreen),
        Switch(Key.hiddenAppsLikeMinimized, true, \.hiddenAppsLikeMinimized),
        Switch(Key.currentDisplayOnly, false, \.currentDisplayOnly),
        Switch(Key.currentDesktopOnly, false, \.currentDesktopOnly),
    ]

    @Test func switchesAreReadSavedAndOnlyBooleansCount() {
        for item in Self.switches {
            let (key, standard) = (item.key, item.standard)
            let path = item.path
            #expect(settings()[keyPath: path] == standard, "\(key) absent")
            #expect(settings([key: true])[keyPath: path], "\(key) on")
            #expect(!settings([key: false])[keyPath: path], "\(key) off")
            for wrong in ["YES", 1, 0, 0.5, [true], Data()] as [Any] {
                #expect(settings([key: wrong])[keyPath: path] == standard, "\(key) is \(wrong)")
            }
            let store = TestDefaults()
            SwitcherSettings(defaults: store.defaults)[keyPath: path] = !standard
            #expect(store[key] as? Bool == !standard, "\(key) saved")
        }
    }

    @Test func choicesAreReadAndSavedByName() {
        #expect(settings([Key.layout: "icons"]).layout == .icons)
        #expect(settings([Key.layout: "simple"]).layout == .simple)
        #expect(settings([Key.previewSize: "extraLarge"]).previewSize == .extraLarge)
        #expect(settings([Key.minimizedPlacement: "end"]).minimizedPlacement == .end)
        #expect(settings([Key.minimizedPlacement: "hidden"]).minimizedPlacement == .hidden)
        #expect(settings([Key.windowlessApps: "none"]).windowlessApps == .none)
        #expect(settings([Key.placement: "activeWindow"]).placement == .activeWindow)
        #expect(settings([Key.placement: "menuBar"]).placement == .menuBar)
        let store = TestDefaults()
        let settings = SwitcherSettings(defaults: store.defaults)
        settings.layout = .simple
        settings.previewSize = .large
        settings.minimizedPlacement = .end
        settings.windowlessApps = .all
        settings.placement = .menuBar
        #expect(store[Key.layout] as? String == "simple" && store[Key.previewSize] as? String == "large")
        #expect(store[Key.minimizedPlacement] as? String == "end" && store[Key.windowlessApps] as? String == "all")
        #expect(store[Key.placement] as? String == "menuBar")
    }

    @Test func unknownWordsAndOtherTypesCountAsAbsent() {
        for wrong in ["Previews", "", "grid", 1, true, ["icons"]] as [Any] {
            let settings = settings([
                Key.layout: wrong, Key.previewSize: wrong, Key.minimizedPlacement: wrong,
                Key.windowlessApps: wrong, Key.placement: wrong,
            ])
            #expect(settings.layout == .previews && settings.previewSize == .normal)
            #expect(settings.minimizedPlacement == .normal && settings.windowlessApps == .finder)
            #expect(settings.placement == .pointer)
        }
    }

    @Test(arguments: [(0, 0), (250, 250), (500, 500), (501, 500), (-1, 0), (Int.max, 500), (Int.min, 0)])
    func theDelayIsKeptInRange(stored: Int, read: Int) {
        #expect(settings([Key.appearanceDelay: stored]).appearanceDelay == read)
    }

    @Test(arguments: [(0, 0), (1, 2), (2, 2), (10, 10), (11, 10), (-1, 0), (-5, 0), (Int.max, 10)])
    func columnsAreNoneOrTwoToTen(stored: Int, read: Int) {
        #expect(settings([Key.maximumColumns: stored]).maximumColumns == read)
    }

    @Test func numbersOfAnotherTypeCountAsAbsent() {
        for wrong in ["200", true, 99.5, [3], Data()] as [Any] {
            let settings = settings([Key.appearanceDelay: wrong, Key.maximumColumns: wrong])
            #expect(settings.appearanceDelay == 100 && settings.maximumColumns == 0)
        }
    }

    @Test func rulesDropOnlyWhatCannotBeRead() {
        let stored: [String: Any] = [
            " com.apple.Safari ": "never", "com.apple.mail": "windowsOnly", "com.apple.Music": "showWithoutWindows",
            "  ": "never", "": "never", "a.b": "sometimes", "c.d": 3,
        ]
        let settings = settings([Key.appRules: stored])
        #expect(
            settings.appRules == [
                "com.apple.Safari": .never, "com.apple.mail": .windowsOnly, "com.apple.Music": .showWithoutWindows,
            ])
        #expect(self.settings([Key.appRules: "never"]).appRules.isEmpty)
        #expect(self.settings([Key.appRules: ["a.b"]]).appRules.isEmpty)
    }

    @Test func listsAreSavedAsPlainValues() {
        let store = TestDefaults()
        let settings = SwitcherSettings(defaults: store.defaults)
        settings.appRules = ["a.b": .windowsOnly]
        settings.previewPausedApps = ["c.d"]
        #expect(store[Key.appRules] as? [String: String] == ["a.b": "windowsOnly"])
        #expect(store[Key.previewPausedApps] as? [String] == ["c.d"])
        #expect(SwitcherSettings(defaults: store.defaults).previewPausedApps == ["c.d"])
        #expect(self.settings([Key.previewPausedApps: "c.d"]).previewPausedApps.isEmpty)
        #expect(self.settings([Key.previewPausedApps: [1, 2]]).previewPausedApps.isEmpty)
    }

    @Test func replacingCommandTabKeepsEveryAppReachable() throws {
        let store = TestDefaults([Key.windowlessApps: "none"])
        let settings = SwitcherSettings(defaults: store.defaults)
        #expect(settings.keepsEveryAppReachable && settings.listOptions.windowlessApps == .all)
        #expect(settings.windowlessApps == .none && store[Key.windowlessApps] as? String == "none")
        settings.replacesSystemSwitcher = false
        #expect(!settings.keepsEveryAppReachable && settings.listOptions.windowlessApps == .none)
        settings.replacesSystemSwitcher = true
        settings.setShortcut(SwitcherShortcut(keyCode: 48, modifiers: .control), for: .apps)
        #expect(settings.listOptions.windowlessApps == .none)
    }

    @Test func changesAreReportedAfterTheyAreSaved() {
        let store = TestDefaults()
        let settings = SwitcherSettings(defaults: store.defaults)
        var seen: [Bool?] = []
        settings.onChange = { seen.append(store[Key.enabled] as? Bool) }
        settings.isEnabled = true
        settings.isEnabled = false
        #expect(seen == [true, false])
    }

    @Test func readingSavesNothing() {
        let store = TestDefaults()
        _ = SwitcherSettings(defaults: store.defaults).listOptions
        #expect(store.defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("switcher.") }.isEmpty)
    }
}

/// Which keys each shortcut has, and which of them work.
@MainActor
struct SwitcherSettingsShortcutTests {
    private typealias Key = SwitcherSettings.Key

    private func settings(_ values: [String: Any] = [:]) -> SwitcherSettings { .stored(values) }

    @Test func shortcutsAreSavedAsJSONAndDamagedOnesCountAsAbsent() throws {
        let store = TestDefaults([Key.shortcut(.windows): Data("{}".utf8), Key.shortcut(.allWindows): "⌥⇥"])
        let settings = SwitcherSettings(defaults: store.defaults)
        #expect(settings.shortcut(.windows) == ShortcutSlot.windows.standard)
        #expect(settings.shortcut(.allWindows) == ShortcutSlot.allWindows.standard)
        #expect(settings.setShortcut(SwitcherShortcut(keyCode: 12, modifiers: [.control, .shift]), for: .apps))
        let saved = try #require(store[Key.shortcut(.apps)] as? Data)
        #expect(String(bytes: saved, encoding: .utf8) == #"{"keyCode":12,"modifiers":12}"#)
        #expect(SwitcherSettings(defaults: store.defaults).shortcut(.apps).keyCode == 12)
    }

    @Test func twoShortcutsCannotHaveTheSameKeys() {
        let store = TestDefaults()
        let settings = SwitcherSettings(defaults: store.defaults)
        let commandTab = ShortcutSlot.apps.standard
        #expect(settings.owner(of: commandTab, except: .windows) == .apps)
        #expect(settings.owner(of: commandTab, except: .apps) == nil)
        #expect(!settings.setShortcut(commandTab, for: .windows))
        #expect(settings.shortcut(.windows) == ShortcutSlot.windows.standard)
        #expect(store[Key.shortcut(.windows)] == nil)
        settings.isAllWindowsEnabled = true
        #expect(!settings.setShortcut(ShortcutSlot.allWindows.standard, for: .apps))
        #expect(settings.shortcut(.apps) == commandTab && settings.allWindowsClash == nil)
    }

    @Test func aShortcutThatIsOffKeepsItsKeysFromNoOther() {
        let settings = settings()
        let optionTab = ShortcutSlot.allWindows.standard
        #expect(settings.owner(of: optionTab, except: .apps) == nil && settings.setShortcut(optionTab, for: .apps))
        #expect(settings.activeShortcuts[.apps] == optionTab)
        // Turned on, it does nothing until it has keys of its own; those of the other stay.
        settings.isAllWindowsEnabled = true
        #expect(settings.allWindowsClash == .apps)
        #expect(settings.activeShortcuts == [.apps: optionTab, .windows: ShortcutSlot.windows.standard])
        #expect(!settings.setShortcut(optionTab, for: .allWindows) && settings.setShortcut(optionTab, for: .apps))
        #expect(settings.setShortcut(SwitcherShortcut(keyCode: 48, modifiers: .control), for: .allWindows))
        #expect(settings.allWindowsClash == nil && settings.activeShortcuts.count == 3)
    }

    /// As saved by someone who has had ⌥Tab as the main shortcut all along.
    @Test func aSavedShortcutStaysWhateverTheThirdHas() {
        let optionTab = Data(#"{"keyCode":48,"modifiers":2}"#.utf8)
        for isOn in [false, true] {
            let settings = settings([Key.shortcut(.apps): optionTab, Key.allWindowsEnabled: isOn])
            #expect(settings.shortcut(.apps) == ShortcutSlot.allWindows.standard)
            #expect(Set(settings.activeShortcuts.keys) == [.apps, .windows])
        }
    }

    @Test func theThirdShortcutWorksOnlyWhenTurnedOn() {
        #expect(Set(settings().activeShortcuts.keys) == [.apps, .windows])
        #expect(Set(settings([Key.allWindowsEnabled: true]).activeShortcuts.keys) == Set(ShortcutSlot.allCases))
    }
}

extension SwitcherSettings {
    /// The settings as they are read when `values` are stored.
    fileprivate static func stored(_ values: [String: Any]) -> SwitcherSettings {
        let store = TestDefaults(values)
        return withExtendedLifetime(store) { SwitcherSettings(defaults: store.defaults) }
    }
}
