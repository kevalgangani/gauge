import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SwitcherFeature

/// What each tab of the switcher's page offers, by what VoiceOver finds there: which rows, what
/// they show for a new user, what they save and when they can be used.
@Suite(.showsNothing, .survivesRunLoopStops)
@MainActor
struct SettingsTabsTests {
    let store = TestDefaults()
    let settings: SwitcherSettings
    let gate: SwitcherGate
    let recorder: ShortcutRecorder

    init() {
        settings = SwitcherSettings(defaults: store.defaults)
        settings.isEnabled = true
        let keeper = SystemShortcutKeeper(shortcuts: FakeSystemShortcuts(), defaults: store.defaults)
        gate = SwitcherGate(keys: FakeKeys(), keeper: keeper) { Conditions() }
        recorder = ShortcutRecorder(settings: settings, gate: gate) {}
        gate.apply(isEnabled: true, table: ShortcutTable(settings.activeShortcuts), replacesSystemShortcuts: false)
    }

    /// Runs `check` on the rows of `tab`.
    func on(_ tab: SwitcherSettingsTab, check: (Rows) throws -> Void) rethrows {
        let (window, root) = GaugeTestSupport.AccessibilityElement.host(
            SwitcherSettingsView(
                tab: tab, settings: settings, gate: gate, recorder: recorder, permissions: SwitcherPermissions()))
        defer { window.close() }
        try check(Rows(root: root))
    }

    @MainActor
    struct Rows {
        let root: GaugeTestSupport.AccessibilityElement

        func elements(_ role: NSAccessibility.Role) -> [GaugeTestSupport.AccessibilityElement] {
            root.all.filter { $0.role == role.rawValue }
        }

        var headings: [String] { root.all.filter { $0.role == "AXHeading" }.map(\.label) }
        var texts: [String] { elements(.staticText).map(\.text) }

        /// The first element of `role` after the text `title`, as a row has it after its name.
        func control(_ role: NSAccessibility.Role, after title: String) -> GaugeTestSupport.AccessibilityElement? {
            let all = root.all
            guard let start = all.firstIndex(where: { $0.text == title }) else { return nil }
            return all[start...].first { $0.role == role.rawValue }
        }

        func toggle(_ title: String) -> GaugeTestSupport.AccessibilityElement? {
            root.first(.checkBox, label: title) ?? control(.checkBox, after: title)
        }

        func segment(_ name: String) -> GaugeTestSupport.AccessibilityElement? { root.first(.radioButton, label: name) }
    }

    @Test func theTabsAreTheFourOfTheBoardsInOrder() {
        #expect(SwitcherSettingsTab.allCases.map(\.rawValue) == ["shortcuts", "appearance", "windows", "apps"])
        #expect(
            SwitcherSettingsTab.allCases.map { String(localized: $0.title) }
                == ["Shortcuts", "Appearance", "Windows", "Apps"])
    }

    // MARK: - Switches

    struct Flag: Sendable {
        let tab: SwitcherSettingsTab
        let title: String
        let key: String
        let standard: Bool
    }

    private nonisolated static let flags = [
        Flag(tab: .shortcuts, title: "All windows", key: "switcher.shortcut.allWindows.enabled", standard: false),
        Flag(
            tab: .shortcuts, title: "Replace macOS's shortcuts on the same keys",
            key: "switcher.replacesSystemSwitcher", standard: true),
        Flag(tab: .appearance, title: "Show only the pictures", key: "switcher.minimalPreviews", standard: false),
        Flag(
            tab: .appearance, title: "Ignore the pointer until it clicks", key: "switcher.ignoresHover",
            standard: false),
        Flag(tab: .windows, title: "List fullscreen windows", key: "switcher.showsFullscreen", standard: true),
        Flag(
            tab: .windows, title: "Leave out windows on other Spaces", key: "switcher.currentDesktopOnly",
            standard: false),
        Flag(
            tab: .windows, title: "Leave out windows on other displays", key: "switcher.currentDisplayOnly",
            standard: false),
        Flag(tab: .windows, title: "List each app once", key: "switcher.oneEntryPerApp", standard: false),
    ]

    @Test(arguments: flags)
    func aSwitchShowsItsDefaultAndSavesUnderItsKey(flag: Flag) throws {
        try on(flag.tab) { rows in
            let toggle = try #require(rows.toggle(flag.title))
            #expect(toggle.text == (flag.standard ? "1" : "0"))
            toggle.press(until: { store[flag.key] as? Bool == !flag.standard })
            #expect(store[flag.key] as? Bool == !flag.standard)
        }
    }

    // MARK: - Shortcuts

    @Test func theShortcutsTabHasItsRowsAndPermissions() {
        on(.shortcuts) { rows in
            #expect(rows.headings == ["Shortcuts", "Permissions"])
            for text in [
                "All apps and windows", "Windows of the app in front", "All windows",
                "Every app's windows, without apps that have none.",
                "macOS's shortcuts work again as soon as the switcher is off or Gauge quits.",
                "Hold the modifier keys to keep it open and let go to choose. Add Shift to go backwards.",
                String(localized: AccessibilityList.name),
                "Needed to see the shortcuts and to list and bring forward windows.",
                "Screen Recording", "Only for pictures of windows. Without it, app icons take their place.",
            ] {
                #expect(rows.texts.contains(text), "\(text)")
            }
        }
    }

    @Test func theThirdShortcutHasItsKeysOnlyWhileItIsOn() {
        let keys = settings.shortcut(.allWindows).displayText
        on(.shortcuts) { #expect($0.root.first(.button, label: keys) == nil) }
        settings.isAllWindowsEnabled = true
        on(.shortcuts) { #expect($0.root.first(.button, label: keys) != nil) }
    }

    @Test func recordingAndRefusedKeysAreExplained() {
        recorder.begin(.windows, in: nil)
        recorder.record(ShortcutSlot.apps.standard)
        on(.shortcuts) { rows in
            #expect(rows.root.first(.button, label: "Press New Keys") != nil)
            #expect(rows.texts.contains("They need ⌘, ⌥ or ⌃. Esc keeps the ones there are."))
            #expect(rows.texts.contains("Those keys belong to “All apps and windows”."))
        }
    }

    @Test func aThirdShortcutWithAnothersKeysSaysSo() {
        settings.setShortcut(ShortcutSlot.allWindows.standard, for: .apps)
        settings.isAllWindowsEnabled = true
        on(.shortcuts) { rows in
            #expect(
                rows.texts.contains(
                    "“All apps and windows” has the same keys. Give this one others to make it work."))
        }
    }

    /// Above the shortcuts, where it is seen at once, and again with the permissions.
    @Test func whyTheSwitcherStandsAsideIsSaidAboveTheShortcutsAndWithThePermissions() {
        let explanation = String(localized: PermissionSettings.explanation(of: .secureInput))
        on(.shortcuts) { #expect(!$0.texts.contains(explanation)) }
        gate.conditionsChanged(to: Conditions(hasSecureInput: true))
        on(.shortcuts) { rows in
            let places = rows.root.all.map { $0.role == "AXHeading" ? $0.label : $0.text }
                .filter { ["Shortcuts", "Permissions", explanation].contains($0) }
            #expect(places == [explanation, "Shortcuts", "Permissions", explanation])
        }
    }

    // MARK: - Appearance

    @Test func theLayoutIsChosenFromThreeTiles() throws {
        let names = ["Pictures of Windows", "App Icons and Pictures", "App Icons and Titles"]
        try on(.appearance) { rows in
            #expect(rows.headings == ["Layout", "Size and contents", "Opening"])
            let tiles = try names.map { try #require(rows.segment($0)) }
            #expect(tiles.map(\.text) == ["1", "0", "0"])
            tiles[2].press(until: { store["switcher.layout"] as? String == "simple" })
            #expect(store["switcher.layout"] as? String == "simple")
            tiles[1].press(until: { store["switcher.layout"] as? String == "icons" })
            #expect(store["switcher.layout"] as? String == "icons")
        }
    }

    @Test func theChoicesOfAppearanceShowTheirDefaults() throws {
        try on(.appearance) { rows in
            #expect(rows.segment("Normal")?.text == "1")
            let extraLarge = try #require(rows.segment("Extra Large"))
            extraLarge.press(until: { store["switcher.previewSize"] as? String == "extraLarge" })
            #expect(store["switcher.previewSize"] as? String == "extraLarge")
            #expect(rows.root.first(.popUpButton, label: "Most windows in a row")?.text == "Automatic")
            #expect(rows.root.first(.popUpButton, label: "Open on the display")?.text == "With the pointer")
            let slider = try #require(rows.root.first(.slider))
            #expect(slider.label == "Wait before opening")
            #expect(rows.texts.contains("Letting go sooner switches without showing anything."))
            inOwnRunLoop({ slider.increment() }, until: { store["switcher.appearanceDelay"] as? Int == 125 })
            #expect(store["switcher.appearanceDelay"] as? Int == 125)
        }
    }

    @Test func noWaitReadsAsNone() {
        settings.appearanceDelay = 0
        on(.appearance) { #expect($0.root.first(.slider)?.valueDescription == "None") }
    }

    /// The highlight follows Reduce Motion, so there is nothing to choose.
    @Test func thereIsNoSwitchForTheHighlight() {
        on(.appearance) { #expect(!$0.texts.contains("Move the highlight without animation")) }
    }

    @Test(arguments: SwitcherLayout.allCases)
    func onlyWhatTheLayoutUsesIsOffered(layout: SwitcherLayout) throws {
        settings.layout = layout
        let isGrid = layout == .previews
        try on(.appearance) { rows in
            #expect((rows.toggle("Show only the pictures") != nil) == isGrid)
            #expect((rows.root.first(.popUpButton, label: "Most windows in a row") != nil) == isGrid)
            #expect((rows.toggle("Show which keys can be used") != nil) == !isGrid)
            if !isGrid {
                let hints = try #require(rows.toggle("Show which keys can be used"))
                #expect(hints.text == "1")
                hints.press(until: { store["switcher.showsHints"] as? Bool == false })
                #expect(store["switcher.showsHints"] as? Bool == false)
            }
        }
        on(.apps) { rows in
            #expect(rows.headings.contains("No new pictures in these apps") == layout.showsPictures)
        }
    }

    // MARK: - Windows

    @Test func theWindowsTabShowsItsChoices() throws {
        settings.replacesSystemSwitcher = false
        try on(.windows) { rows in
            #expect(rows.headings == ["Windows", "Apps"])
            #expect(rows.segment("By Last Use")?.text == "1" && rows.segment("Finder")?.text == "1")
            // By last use is where hidden apps' windows are anyway.
            #expect(rows.toggle("Treat hidden apps' windows the same") == nil)
            let noApps = try #require(rows.segment("None"))
            noApps.press(until: { store["switcher.windowlessApps"] as? String == "none" })
            #expect(store["switcher.windowlessApps"] as? String == "none")
            let atEnd = try #require(rows.segment("At the End"))
            atEnd.press(until: { store["switcher.minimizedPlacement"] as? String == "end" })
            #expect(store["switcher.minimizedPlacement"] as? String == "end")
        }
        try on(.windows) { rows in
            let hidden = try #require(rows.toggle("Treat hidden apps' windows the same"))
            #expect(hidden.text == "1")
            hidden.press(until: { store["switcher.hiddenAppsLikeMinimized"] as? Bool == false })
            #expect(store["switcher.hiddenAppsLikeMinimized"] as? Bool == false)
        }
    }

    @Test func allAppsAreListedAndFixedWhileCommandTabIsReplaced() {
        settings.windowlessApps = .none
        on(.windows) { rows in
            #expect(rows.segment("All")?.text == "1" && rows.segment("None")?.isEnabled == false)
            #expect(
                rows.texts.contains(
                    "While ⌘⇥ opens Gauge's switcher, apps without a window are always listed. Your own choice is kept."
                ))
        }
        #expect(store["switcher.windowlessApps"] as? String == "none")
    }

    // MARK: - Apps

    private static let calculator = URL(filePath: "/System/Applications/Calculator.app")
    private static let chess = URL(filePath: "/System/Applications/Chess.app")

    @Test func appsAreAddedOnceAndRemoved() throws {
        settings.appRules = ["com.apple.Chess": .windowsOnly]
        settings.addRules(forAppsAt: [Self.calculator, Self.chess, Self.calculator])
        // A new rule leaves the app out; one that is there stays.
        #expect(settings.appRules == ["com.apple.calculator": .never, "com.apple.Chess": .windowsOnly])
        settings.pauseNewPictures(inAppsAt: [Self.chess, Self.chess])
        settings.pauseNewPictures(inAppsAt: [Self.chess, Self.calculator])
        #expect(settings.previewPausedApps == ["com.apple.Chess", "com.apple.calculator"])
        try on(.apps) { rows in
            #expect(rows.headings == ["Rules for single apps", "No new pictures in these apps"])
            #expect(rows.root.first(.popUpButton, label: "Calculator")?.text == "Never listed")
            #expect(rows.elements(.button).filter { $0.label == "Add Apps" }.count == 2)
            #expect(rows.texts.contains("A rule comes before the choices in Windows."))
            let trash = try #require(rows.root.first(.button, label: "Remove Calculator"))
            trash.press(until: { settings.appRules["com.apple.calculator"] == nil })
        }
        #expect(store["switcher.appRules"] as? [String: String] == ["com.apple.Chess": "windowsOnly"])
        #expect(settings.previewPausedApps.count == 2)
        settings.appRules = [:]
        try on(.apps) { rows in
            let trash = try #require(rows.root.first(.button, label: "Remove Calculator"))
            trash.press(until: { settings.previewPausedApps == ["com.apple.Chess"] })
        }
        #expect(store["switcher.previewPausedApps"] as? [String] == ["com.apple.Chess"])
    }

    // MARK: - The switcher off

    @Test(arguments: SwitcherSettingsTab.allCases)
    func nothingCanBeChangedWhileTheSwitcherIsOff(tab: SwitcherSettingsTab) {
        settings.appRules = ["com.apple.calculator": .never]
        settings.isEnabled = false
        on(tab) { rows in
            let roles: [NSAccessibility.Role] = [.button, .checkBox, .slider, .popUpButton, .radioButton]
            let controls = roles.flatMap { rows.elements($0) }.filter { !$0.label.isEmpty || !$0.text.isEmpty }
            #expect(!controls.isEmpty)
            #expect(controls.filter(\.isEnabled).map(\.label) == [])
        }
    }
}

// MARK: - Pressing

extension SettingsTabsTests {
    /// By VoiceOver too, though the row shows the name and not the switch.
    @Test func theThirdShortcutsSwitchCanBePressed() throws {
        try on(.shortcuts) { rows in
            let toggle = try #require(rows.root.first(.checkBox, label: "All windows"))
            toggle.press { settings.isAllWindowsEnabled }
            #expect(settings.isAllWindowsEnabled)
        }
    }
}
