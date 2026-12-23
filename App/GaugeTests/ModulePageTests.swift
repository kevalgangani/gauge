import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import HotkeyKit
import SwiftUI
import Testing

@testable import Gauge

/// What the tests of a module's page start from: settings of their own, and the page in a window.
///
/// Suites of it are serialized, because the tests of one share a stable defaults suite, cleared in
/// `init` and `deinit`.
@MainActor
class ModulePageTests {
    let settings: SettingsStore
    let defaults: UserDefaults
    private let suiteName: String

    init() throws {
        suiteName = "test.gauge.\(Self.self)"
        defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func makeModel(_ features: [any Feature]) -> SettingsModel {
        let sampler = Sampler()
        let controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, activator: CombinedQuietActivator())
        return SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
    }

    func customization(wells: [DropdownColorWell] = []) -> DropdownCustomization {
        DropdownCustomization(
            featureID: PageFeature<AlphaID>.id,
            sections: [DropdownSection(id: "graph", title: "Graph"), DropdownSection(id: "cores", title: "Cores")],
            colorWells: wells, settings: settings)
    }

    static let rule = WarningRule(
        comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: true)

    /// Every text on the tab of the first module's page.
    func texts(on tab: SettingsTab, of model: SettingsModel) throws -> [String] {
        try onPage(tab, of: model) { view in
            AccessibilityElement(of: view).all.flatMap { [$0.text, $0.label] }.filter { !$0.isEmpty }
        }
    }

    /// Runs `body` with the first module's page, open at `tab`.
    func onPage<Result>(
        _ tab: SettingsTab, of model: SettingsModel, _ body: (NSView) throws -> Result
    ) throws -> Result {
        let window = page(tab, of: model)
        defer { window.close() }
        return try body(#require(window.contentView))
    }

    /// The first module's page, open at `tab`, in a window as wide as its place in Settings.
    func page(_ tab: SettingsTab, of model: SettingsModel, sizer: SettingsWindowSizer? = nil) -> NSWindow {
        let module = model.modules[0]
        model.destination = .module(module.id, tab)
        let hotkeys = DropdownHotkeys(featureIDs: [module.id], store: MemoryHotkeyStore(), setActions: { _ in })
        let window = ActiveApp.Window(
            contentRect: NSRect(x: 0, y: 0, width: 686, height: 588), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        let view = NSHostingView(
            rootView: ModuleSettingsPane(model: model, module: module)
                .environment(hotkeys)
                .environment(AlertPermission(provider: FakeAlertNotifier()))
                .environment(\.settingsWindowSizer, sizer))
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return window
    }
}

/// A module whose page is what a test makes it; its items are "one" unless told otherwise.
@MainActor
final class PageFeature<ID: CombinedTestID>: Feature {
    static var id: FeatureID { ID.id }
    static var displayName: LocalizedStringResource { LocalizedStringResource(stringLiteral: ID.id.rawValue) }
    static var symbolName: String { "circle" }

    let isAvailable = true
    var itemIDs = ["one"]
    var rules: [String: WarningRule] = [:]
    /// The item whose limit an item uses.
    var sharedLimits: [String: String] = [:]
    /// The text of the one row the module adds to a tab.
    var rows: [SettingsTab: String] = [:]
    /// The text of the one row the module adds to one of the app's groups.
    var groupRows: [SettingsRowGroup: String] = [:]
    /// The text of the row it has, by mistake, below any shortcut.
    var anyShortcutsRow: String?
    /// The item Settings shows an item as a style of.
    var presentedUnder: [String: String] = [:]
    /// The items that are off at first.
    var hiddenItemIDs: Set<String> = []
    var makeSettingsView: () -> AnyView? = { nil }
    var settingsView: AnyView? {
        get { makeSettingsView() }
        set { makeSettingsView = { newValue } }
    }
    var dropdownCustomization: DropdownCustomization?
    var shortcuts: [FeatureShortcut] = []

    var menuBarItems: [MenuBarItem] {
        itemIDs.map { id in
            MenuBarItem(
                id: id, title: LocalizedStringResource(stringLiteral: id), caption: "Item", symbolName: "circle",
                tint: .gray, defaultEnabled: !hiddenItemIDs.contains(id), presentedUnder: presentedUnder[id],
                warningRule: rules[id], warningSettingsID: sharedLimits[id],
                reading: { MenuBarReading(valueText: "1", fraction: 0.1, warningValue: nil) })
        }
    }

    func settingsSections(in tab: SettingsTab) -> AnyView? {
        rows[tab].map { text in AnyView(Section { Text(verbatim: text) }) }
    }

    func settingsRows(in group: SettingsRowGroup) -> AnyView? {
        if case .shortcut = group, let anyShortcutsRow { return AnyView(Text(verbatim: anyShortcutsRow)) }
        return groupRows[group].map { AnyView(Text(verbatim: $0)) }
    }

    var detailView = AnyView(Color.clear.frame(width: 320, height: 40))
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
