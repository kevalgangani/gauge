import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HotkeyKit
import SwiftUI
import Testing

@testable import Gauge

/// Every option of 1.7.0 is still there: its control shows the value that was saved, and using it saves
/// what 1.7.0 would read, under the same key and nowhere else.
@MainActor
@Suite(.serialized)
struct OptionsOf170Tests {
    @Test(arguments: OptionOf170.all)
    func anOptionShowsAndSavesItsValue(option: OptionOf170) async throws {
        let modules = StandInModules(saved: try saved(for: option))
        let window = try window(with: option.page, of: modules)
        defer { window.close() }
        // SwiftUI builds the elements in the next turns of the run loop.
        let elements = { self.elements(of: option.page, in: window) }
        #expect(await settles { control(of: option, in: elements()) != nil }, "It has no control: \(option.control)")
        let control = try #require(control(of: option, in: elements()))
        #expect(control.isEnabled)
        let before = modules.saved
        let hasSaved = { modules.saved[option.key] != before[option.key] }
        switch option.control {
        case .toggle:
            #expect(control.text == (isOn(option, in: modules) ? "1" : "0"))
            control.press(until: hasSaved)
        case .press:
            control.press(until: hasSaved)
        case .menu(_, let shows, let pick):
            #expect(control.text == shows)
            Self.choose(pick, in: control, until: hasSaved)
        case .segment(let shows, let pick):
            #expect(control.text == "1", "\(shows)")
            try #require(neighbour(pick, of: shows, in: elements())).press(until: hasSaved)
        case .slider(_, let shows):
            #expect(Double(control.text) == shows)
            inOwnRunLoop({ control.increment() }, until: hasSaved)
        case .color(let name, let shows):
            let well = try #require(window.contentView?.colorWell(named: name))
            #expect(well.color.usingColorSpace(.sRGB).map { Color(nsColor: $0).rgbaColor?.hex } == shows)
            well.pick(.init(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            _ = await settles(hasSaved)
        }
        let after = modules.saved
        #expect(after[option.key].map(Self.plain) == option.saves)
        let others = Set(before.keys).union(after.keys).filter {
            !([option.key] + option.alongWith).contains($0) && before[$0] != after[$0]
        }
        #expect(others.isEmpty)
    }

    /// Every shortcut 1.7.0 could save has its row in General's sheet, which shows its keys.
    @Test func everyShortcutIsInTheSheet() async throws {
        let modules = StandInModules(saved: try SavedSettings.from170())
        let store = MemoryHotkeyStore()
        let prefix = "KeyboardShortcuts_"
        let names = modules.saved.keys.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
        // Keys of its own for each, so that no row can show another's.
        for (index, name) in names.sorted().enumerated() {
            store.setHotkey(Hotkey(carbonKeyCode: 18 + index, carbonModifiers: 6144), named: name)
        }
        let hotkeys = DropdownHotkeys(
            featureIDs: modules.features.map(\.featureID), shortcuts: modules.features.flatMap(\.shortcuts),
            store: store, setActions: { _ in })
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 1_200), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(
            rootView: ShortcutsSheet(model: modules.model).environment(hotkeys))
        for name in names {
            let title = try #require(modules.model.moduleName(forHotkey: name), "\(name)")
            let keys = store.hotkey(named: name)?.displayText
            #expect(
                await settles {
                    window.contentView.map { AccessibilityElement(of: $0).all }?
                        .contains {
                            $0.role == NSAccessibility.Role.textField.rawValue && $0.label == title && $0.text == keys
                        } == true
                }, "\(name)")
        }
    }

    /// Everything 1.7.0 could save is in the table, or is named here with the reason why not.
    @Test func noKeyIsForgotten() throws {
        let table = Set(OptionOf170.all.map(\.key))
        let rest = Set(try SavedSettings.from170().keys).subtracting(table).filter { key in
            !Self.checkedElsewhere.contains { key.hasPrefix($0.key) }
        }
        #expect(rest.isEmpty)
    }

    /// The first part of a key, and where it is checked or why it has no control.
    private static let checkedElsewhere = [
        // Agreed merges: the section's switch, always the footprint, and macOS's own Reduce Motion.
        "cpu.showCores": "SettingsMigrationTests", "memory.processMemory": "merged",
        "switcher.instantSelection": "merged", "network.showBSDNames": "merged: always shown",
        // The same option of another item, copy or module.
        "item.": "the rows of item.cpu above, and MenuBarOf170Tests",
        "module.": "the row of module.memory above, and MenuBarOf170Tests",
        "dropdown.": "the rows of dropdown.cpu above, and DropdownCustomizationTests",
        // Places and lists, changed by dragging and adding.
        "menuBar.": "MenuBarOrderSettingsTests",
        "combined.entry.cpu:graph.text": "the rows of temperature:value above: a graph has no text",
        "switcher.previewPausedApps": "SettingsTabsTests", "switcher.shortcut.": "ShortcutRecorderTests",
        "KeyboardShortcuts_": "the sheet, above",
        // What Gauge remembers, without a control.
        "hasSeenWelcome": "WelcomeModelTests", "devices.known": "DeviceBatteryModelTests",
        "switcher.suppressedSystemShortcuts": "SystemShortcutKeeperTests", "SU": "Sparkle's own",
        // Sound's lists, and what its dropdown changes.
        "sound.cycleOutputs": "SoundSettingsTests", "sound.priority.": "SoundSettingsTests",
        "sound.apps.": "SoundAppsTests and SoundSettingsTests", "sound.mic.": "SoundMicrophoneTests",
        "sound.micMute.": "MicrophoneModelTests",
        // Modules whose redesign isn't merged yet.
        "disk.": "to come",
    ]

    // MARK: - Settings

    /// 1.7.0's settings with the modules on, and what the option needs to show.
    private func saved(for option: OptionOf170) throws -> [String: Any] {
        var saved = try SavedSettings.from170()
        for key in ["module.cpu.enabled", "module.battery.enabled"] { saved[key] = true }
        saved.merge(option.given) { $1 }
        return saved
    }

    /// Whether what a switch stands for is on.
    private func isOn(_ option: OptionOf170, in modules: StandInModules) -> Bool {
        let value = modules.store.defaults.object(forKey: option.key)
        if case .toggle(_, let hides?, _) = option.control { return !(value as? [String] ?? []).contains(hides) }
        if case .toggle(_, _, let lists?) = option.control { return (value as? [String] ?? []).contains(lists) }
        return value as? Bool ?? false
    }

    /// A saved value on one line, as `OptionOf170` writes it.
    private static func plain(_ saved: String) -> String {
        var saved = saved
        // The names in JSON come in any order.
        if let json = try? JSONSerialization.jsonObject(with: Data(saved.utf8)),
            let sorted = try? JSONSerialization.data(withJSONObject: json, options: .sortedKeys)
        {
            saved = String(bytes: sorted, encoding: .utf8) ?? saved
        }
        return saved.replacing(/[\s"\[\]{};]+/, with: " ").trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Pages and controls

    private func window(with page: OptionOf170.Page, of modules: StandInModules) throws -> NSWindow {
        let view: AnyView
        switch page {
        case .module(let id, let tab):
            let module = try #require(modules.model.modules.first { $0.id.rawValue == id })
            #expect(modules.model.tabs(of: module).contains(tab))
            modules.model.destination = .module(module.id, tab)
            view = AnyView(ModuleSettingsPane(model: modules.model, module: module))
        case .switcher(let id):
            let tab = try #require(modules.appSwitcher.tabs.first { $0.id == id })
            view = AnyView(Form { tab.content }.formStyle(.grouped))
        case .combined:
            modules.model.destination = .combined
            view = AnyView(CombinedSettingsPane(model: modules.model))
        case .reading(let id):
            let reading = try #require(modules.model.combined.readings.first { $0.entryID == id })
            view = AnyView(CombinedReadingPopover(model: modules.model, readingID: reading.id))
        case .general, .sidebar:
            let app = try #require(HostApp.delegate)
            modules.model.destination = .general
            view = AnyView(
                SettingsView(model: modules.model, appSwitcher: modules.appSwitcher)
                    .environment(app.updatesModel).environment(app.welcome))
        }
        let window = ActiveApp.Window(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 1_600), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        // The Settings view orders its window in.
        window.alphaValue = 0
        window.contentView = NSHostingView(
            rootView:
                view
                .environment(DropdownHotkeys(featureIDs: ["cpu"], store: MemoryHotkeyStore(), setActions: { _ in }))
                .environment(AlertPermission(provider: FakeAlertNotifier())))
        return window
    }

    /// Everything VoiceOver gets of a page. A table, as the sidebar is, hands out its rows one at a time.
    private func elements(of page: OptionOf170.Page, in window: NSWindow) -> [AccessibilityElement] {
        guard case .sidebar = page else { return AccessibilityElement(of: window).all }
        window.contentView?.layoutSubtreeIfNeeded()
        guard let table = window.contentView?.firstOutline else { return [] }
        return (0..<table.numberOfRows)
            .compactMap { table.view(atColumn: 0, row: $0, makeIfNecessary: true) }
            .flatMap { AccessibilityElement(of: $0).all }
    }

    private func control(of option: OptionOf170, in all: [AccessibilityElement]) -> AccessibilityElement? {
        func named(_ role: NSAccessibility.Role, _ name: String) -> AccessibilityElement? {
            all.first { $0.role == role.rawValue && $0.label.hasPrefix(name) }
        }
        switch option.control {
        case .toggle(let name, _, _): return named(.checkBox, name) ?? toggle(after: name, in: all)
        case .press(let name): return named(.button, name)
        case .menu(let name, _, _): return named(.popUpButton, name)
        case .segment(let shows, _):
            return all.first {
                $0.role == NSAccessibility.Role.radioButton.rawValue && $0.label == shows && $0.text == "1"
            }
        case .slider(let name, _): return named(.slider, name)
        case .color(let name, _): return named(.colorWell, name)
        }
    }

    /// A switch of a form has its name in the text before it.
    private func toggle(after name: String, in all: [AccessibilityElement]) -> AccessibilityElement? {
        guard let text = all.firstIndex(where: { [$0.text, $0.label].contains(name) }) else { return nil }
        return all[text...].first { $0.role == NSAccessibility.Role.checkBox.rawValue }
    }

    /// The segment `name` of the same group as the chosen `shows`.
    private func neighbour(_ name: String, of shows: String, in all: [AccessibilityElement]) -> AccessibilityElement? {
        all.lazy.filter { $0.role == NSAccessibility.Role.radioGroup.rawValue }
            .map { $0.all.filter { $0.role == NSAccessibility.Role.radioButton.rawValue } }
            .first { group in group.contains { $0.label == shows && $0.text == "1" } }?
            .first { $0.label == name }
    }

    /// Opens a menu and picks from it, once it is up.
    private static func choose(_ title: String, in popUp: AccessibilityElement, until hasSaved: () -> Bool) {
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { note in
            nonisolated(unsafe) let menu = note.object as? NSMenu
            let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
                MainActor.assumeIsolated {
                    menu?.cancelTrackingWithoutAnimation()
                    guard let menu, menu.indexOfItem(withTitle: title) >= 0 else { return }
                    menu.performActionForItem(at: menu.indexOfItem(withTitle: title))
                }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        popUp.press(until: hasSaved)
    }
}

extension NSView {
    /// The first list with levels below this view: the sidebar.
    fileprivate var firstOutline: NSOutlineView? {
        for view in subviews {
            if let outline = view as? NSOutlineView ?? view.firstOutline { return outline }
        }
        return nil
    }

    /// The colour well below this view that VoiceOver calls `name`.
    fileprivate func colorWell(named name: String) -> NSColorWell? {
        for view in subviews {
            if let well = view as? NSColorWell, well.accessibilityLabel() == name { return well }
            if let well = view.colorWell(named: name) { return well }
        }
        return nil
    }
}
