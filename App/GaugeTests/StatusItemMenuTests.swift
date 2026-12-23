import AppKit
import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins the menu a right click on a menu bar item opens.
@MainActor
@Suite(.serialized)
final class StatusItemMenuTests {
    private let defaults: UserDefaults
    private let settings: SettingsStore

    init() {
        defaults = UserDefaults(suiteName: Self.suiteName) ?? .standard
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.StatusItemMenuTests"

    private let choices = [
        StyleChoice(itemID: "cpu", style: .value, name: "Symbol & Value"),
        StyleChoice(itemID: "cpu", style: .graph, name: "Graph"),
    ]
    private let command = DropdownMenuItem(id: "monitor", title: "Open Activity Monitor") {}

    private func titles(_ entries: [StatusItemMenuEntry]) -> [String] { entries.map(\.title) }

    @Test func theEntriesAreInTheOrderDrawn() {
        let entries = StatusItemMenu.entries(
            command: command, choices: choices, selected: choices[1], isPaused: false, itemTitle: "CPU")
        #expect(
            titles(entries) == [
                "Open Activity Monitor", "Edit Dropdown", "Change Style", "-", "Pause Monitoring", "Hide CPU", "-",
                "Gauge Settings", "Quit Gauge",
            ])
    }

    @Test func whatAnItemDoesNotHaveIsLeftOut() {
        let entries = StatusItemMenu.entries(
            command: nil, choices: [choices[0]], selected: choices[0], isPaused: true, itemTitle: "Keep Awake",
            canEditDropdown: false)
        // Nothing to set apart from what follows, so no line at the top either.
        #expect(titles(entries) == ["Resume Monitoring", "Hide Keep Awake", "-", "Gauge Settings", "Quit Gauge"])
    }

    @Test func theStyleInUseIsTicked() throws {
        let menu = StatusItemMenu.menu(
            StatusItemMenu.entries(
                command: command, choices: choices, selected: choices[1], isPaused: false, itemTitle: "CPU"),
            actions: StatusItemMenuActions())
        let styles = try #require(menu.items[2].submenu)
        #expect(styles.items.map(\.title) == ["Symbol & Value", "Graph"])
        #expect(styles.items.map(\.state) == [.off, .on])
    }

    @Test func settingsAndQuitHaveTheirShortcuts() {
        let menu = StatusItemMenu.menu([.settings, .quit], actions: StatusItemMenuActions())
        #expect(menu.items.map(\.keyEquivalent) == [",", "q"])
        #expect(menu.items.allSatisfy { $0.keyEquivalentModifierMask == .command })
    }

    @Test func eachEntryDoesItsOwnThing() throws {
        var done: [String] = []
        let actions = StatusItemMenuActions(
            editDropdown: { done.append("edit") }, choose: { done.append($0.id) },
            togglePause: { done.append("pause") }, hide: { done.append("hide") },
            openSettings: { done.append("settings") }, quit: { done.append("quit") })
        let monitor = DropdownMenuItem(id: "monitor", title: "Open Activity Monitor") { done.append("command") }
        let menu = StatusItemMenu.menu(
            StatusItemMenu.entries(
                command: monitor, choices: choices, selected: nil, isPaused: false, itemTitle: "CPU"),
            actions: actions)
        let styles = try #require(menu.items[2].submenu)
        for item in menu.items where !item.isSeparatorItem && item.submenu == nil {
            (item as? ActionMenuItem)?.run()
        }
        (styles.items[1] as? ActionMenuItem)?.run()
        #expect(done == ["command", "edit", "pause", "hide", "settings", "quit", "cpu:graph"])
    }

    // MARK: In the menu bar

    private func controller(_ features: [any Feature]) async -> StatusBarController {
        let controller = StatusBarController(
            features: features, settings: settings, sampler: Sampler(), activator: QuietDropdownActivator())
        controller.reload()
        try? await Task.sleep(for: .milliseconds(300))
        return controller
    }

    @Test func anItemsMenuIsAboutThatItem() async {
        let controller = await controller([
            MainFeature(itemIDs: ["main"]), SideFeature(itemIDs: ["side"], styles: [.value]),
        ])
        // Its module can't be edited, so there is no Edit Dropdown.
        #expect(
            titles(controller.menuEntries(instanceID: "main")).prefix(5) == [
                "Open Something", "Change Style", "-", "Pause Monitoring", "Hide Item",
            ])
        #expect(!titles(controller.menuEntries(instanceID: "side")).contains("Change Style"))
        controller.pause.toggle()
        #expect(titles(controller.menuEntries(instanceID: "main")).contains("Resume Monitoring"))
        controller.pause.toggle()
    }

    @Test func theCombinedItemHasAMenuToo() async {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        let controller = await controller([MainFeature(itemIDs: ["main"])])
        #expect(
            titles(controller.menuEntries(instanceID: MenuBarInstanceID.combinedID)) == [
                "Pause Monitoring", "Hide Combined", "-", "Gauge Settings", "Quit Gauge",
            ])
    }

    /// Hiding goes through Settings' own rule, which reloads the menu bar.
    @Test func hidingAnItemClosesItsDropdownFirst() async {
        let feature = MainFeature(itemIDs: ["main", "second"])
        let controller = await controller([feature])
        controller.itemActions.hide = { [settings, weak controller] id in
            settings.setEnabled(false, itemID: id)
            controller?.reload()
        }
        controller.toggleDropdown(itemID: "main")
        #expect(await settles { feature.isDetailOpen })
        controller.hideItem("main")
        #expect(await settles { controller.displayedItemIDs == ["second"] })
        #expect(controller.shownDropdownIDs.isEmpty)
        #expect(feature.openCount == 1 && feature.closeCount == 1)
    }

    /// The left click opens the dropdown as before; the right one is added to it.
    @Test func theButtonReactsToBothClicks() async throws {
        let controller = await controller([MainFeature(itemIDs: ["main"])])
        let button = try #require(controller.entries["main"]?.statusItem.button)
        let mask = NSEvent.EventTypeMask(rawValue: UInt64(button.sendAction(on: .rightMouseUp)))
        #expect(mask.contains(.rightMouseUp))
        #expect(mask.contains(.leftMouseUp) || mask.contains(.leftMouseDown))
    }

    /// Pause Monitoring left the dropdown, so VoiceOver has to reach the menu as well.
    @Test func voiceOverCanOpenTheMenu() async throws {
        let controller = await controller([MainFeature(itemIDs: ["main"])])
        let button = try #require(controller.entries["main"]?.statusItem.button)
        #expect(button.accessibilityCustomActions()?.map(\.name) == ["Show Menu"])
    }
}
