import AppKit
import Foundation
import GaugeCore
import GaugeUI
import HistoryKit
import Testing

@testable import Gauge

/// Pins what the right-click menu and the title bar of a dropdown change in Settings.
///
/// Serialized because every test shares one stable defaults suite, cleared in `init` and `deinit`.
@MainActor
@Suite(.serialized)
final class ItemMenuSettingsTests {
    private let defaults: UserDefaults
    private let settings: SettingsStore
    private let controller: StatusBarController
    private let model: SettingsModel
    private let alpha = CombinedTestFeature<AlphaID>(itemIDs: ["one", "two"])

    init() throws {
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
        alpha.presentedUnder = ["two": "one"]
        alpha.dropdownCustomization = DropdownCustomization(
            featureID: AlphaID.id, sections: [DropdownSection(id: "graph", title: "Graph")], colorWells: [],
            settings: settings)
        let features: [any Feature] = [alpha, CombinedTestFeature<BetaID>(itemIDs: ["three"])]
        let sampler = Sampler()
        controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, activator: CombinedQuietActivator())
        model = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        settings.setEnabled(false, itemID: "two")
        model.refreshEntries()
        model.serveMenuBar()
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.ItemMenuSettingsTests"

    /// The menu bar isn't loaded here, so the test host opens no window.
    @Test func editDropdownOpensTheModulesDropdownTab() {
        controller.itemActions.editDropdown(AlphaID.id)
        #expect(model.destination == .module(AlphaID.id, .dropdown))
        #expect(model.openTab(of: model.modules[0]) == .dropdown)
    }

    @Test func theGearOpensTheModulesOwnPage() {
        controller.openSettings(at: .module(BetaID.id))
        #expect(model.destination == .module(BetaID.id, .menuBar))
    }

    /// A style of another item takes the place of this one, and its look with it.
    @Test func changingTheStyleKeepsTheLook() {
        let look = MenuBarAppearance(color: RGBAColor(red: 1, green: 0, blue: 0), textSize: .small)
        model.setAppearance(look, instanceID: "one")
        controller.itemActions.choose(StyleChoice(itemID: "two", style: .graph, name: "Any"), "one")
        #expect(model.instances.map(\.id) == ["two", "three"])
        #expect(model.options(instanceID: "two")?.style == .graph)
        #expect(model.options(instanceID: "two")?.appearance == look)
    }

    /// Each line of the menu asks for its own thing, about its own item.
    @Test func theMenusLinesReachSettings() async throws {
        controller.reload()
        await controller.waitForItems()
        var asked: [String] = []
        controller.itemActions = MenuBarItemActions(
            hide: { asked.append("hide \($0)") }, choose: { asked.append("\($0.id) for \($1)") },
            editDropdown: { asked.append("edit \($0.rawValue)") }, openSettingsPage: { asked.append("open \($0)") })
        let menu = StatusItemMenu.menu(
            controller.menuEntries(instanceID: "one"), actions: controller.menuActions(instanceID: "one"))
        func run(_ title: String, in menu: NSMenu?) throws {
            try #require(menu?.items.first { $0.title == title } as? ActionMenuItem).run()
        }
        try run("Edit Dropdown", in: menu)
        try run("Graph", in: menu.items.first { $0.title == "Change Style" }?.submenu)
        try run("Hide Item", in: menu)
        try run("Gauge Settings", in: menu)
        #expect(
            asked == [
                "edit alpha", "one:graph for one", "hide one", "open \(SettingsDestination.Page.module(AlphaID.id))",
            ])
    }
}
