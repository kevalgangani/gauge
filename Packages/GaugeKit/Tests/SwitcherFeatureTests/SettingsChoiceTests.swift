import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import SwitcherFeature

/// What is chosen on the switcher's page from menus and with its key buttons.
extension SettingsTabsTests {
    @Test func aKeyButtonStartsRecording() throws {
        let keys = settings.shortcut(.windows).displayText
        try on(.shortcuts) { rows in
            let button = try #require(rows.root.first(.button, label: keys))
            inOwnRunLoop({ button.press() }, until: { recorder.slot == .windows })
            #expect(recorder.slot == .windows)
        }
        recorder.end()
    }

    @Test func leavingTheShortcutsTabEndsRecording() {
        let page = Page()
        let (window, _) = GaugeTestSupport.AccessibilityElement.host(
            PageView(
                page: page, settings: settings, gate: gate, recorder: recorder))
        defer { window.close() }
        recorder.begin(.apps, in: nil)
        #expect(recorder.slot == .apps)
        inOwnRunLoop(
            {
                page.tab = .appearance
                window.layoutIfNeeded()
            }, until: { recorder.slot == nil })
        #expect(recorder.slot == nil)
    }

    @Test func choosingFromAMenuSaves() throws {
        try on(.appearance) { rows in
            try choose("4", from: "Most windows in a row", in: rows) { settings.maximumColumns == 4 }
            #expect(store["switcher.maximumColumns"] as? Int == 4)
            try choose("With the menu bar", from: "Open on the display", in: rows) { settings.placement == .menuBar }
            #expect(store["switcher.placement"] as? String == "menuBar")
        }
    }

    @Test func choosingAnAppsRuleSaves() throws {
        settings.appRules = ["com.apple.calculator": .never]
        try on(.apps) { rows in
            try choose("Only with a window", from: "Calculator", in: rows) {
                settings.appRules["com.apple.calculator"] == .windowsOnly
            }
        }
        #expect(store["switcher.appRules"] as? [String: String] == ["com.apple.calculator": "windowsOnly"])
    }

    /// Opens the pop-up button called `name` and picks `title` from its menu, which is there for
    /// a moment.
    private func choose(
        _ title: String, from name: String, in rows: Rows, until tookEffect: () -> Bool
    ) throws {
        let button = try #require(rows.root.first(.popUpButton, label: name))
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { note in
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated { Self.pick(title, in: note.object as? NSMenu) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        inOwnRunLoop({ button.press() }, until: tookEffect)
    }

    /// A menu that has just begun tracking takes a choice only once it is up.
    private static func pick(_ title: String, in menu: NSMenu?) {
        guard let found = menu else { return }
        nonisolated(unsafe) let menu = found
        let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
            MainActor.assumeIsolated {
                menu.cancelTrackingWithoutAnimation()
                let index = menu.indexOfItem(withTitle: title)
                if index >= 0 { menu.performActionForItem(at: index) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }
}

/// Which tab is open, for a test to change.
@MainActor @Observable
private final class Page {
    var tab = SwitcherSettingsTab.shortcuts
}

private struct PageView: View {
    let page: Page
    let settings: SwitcherSettings
    let gate: SwitcherGate
    let recorder: ShortcutRecorder

    var body: some View {
        SwitcherSettingsView(
            tab: page.tab, settings: settings, gate: gate, recorder: recorder, permissions: SwitcherPermissions())
    }
}
