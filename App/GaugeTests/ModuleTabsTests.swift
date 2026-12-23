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

/// Pins which tabs a module's page has, what is on them, and how Settings gets to one.
///
/// Serialized because every test shares one stable defaults suite, cleared in `init` and `deinit`.
@MainActor
@Suite(.serialized)
final class ModuleTabsTests {
    private let defaults: UserDefaults
    private let settings: SettingsStore

    init() throws {
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.ModuleTabsTests"

    private func makeModel(_ features: [any Feature]) -> SettingsModel {
        let sampler = Sampler()
        let controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, activator: CombinedQuietActivator())
        return SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
    }

    private func customization() -> DropdownCustomization {
        DropdownCustomization(
            featureID: PageFeature<AlphaID>.id,
            sections: [DropdownSection(id: "graph", title: "Graph"), DropdownSection(id: "cores", title: "Cores")],
            colorWells: [], settings: settings)
    }

    private func tabs(_ configure: (PageFeature<AlphaID>) -> Void) -> [SettingsTab] {
        let feature = PageFeature<AlphaID>()
        configure(feature)
        let model = makeModel([feature])
        return model.tabs(of: model.modules[0])
    }

    /// The four kinds of module on the boards: CPU, Network, Keep Awake and Battery.
    @Test func aPageHasTheTabsWithSomethingOnThem() {
        #expect(
            tabs {
                $0.dropdownCustomization = customization()
                $0.rules = ["one": Self.rule]
            } == [.menuBar, .dropdown, .alerts])
        #expect(
            tabs {
                $0.dropdownCustomization = customization()
                $0.rows[.options] = "Options row"
            } == [.menuBar, .dropdown, .options])
        #expect(tabs { $0.rows[.options] = "Options row" } == [.menuBar, .options])
        #expect(
            tabs {
                $0.dropdownCustomization = customization()
                $0.rules = ["one": Self.rule]
                $0.rows[.options] = "Options row"
            } == [.menuBar, .dropdown, .alerts, .options])
        // Rows of the module's own are enough for a tab.
        #expect(
            tabs {
                $0.dropdownCustomization = customization()
                $0.rows[.alerts] = "Alerts row"
            } == [.menuBar, .dropdown, .alerts])
        // Sections and colours come from the customization; one without sections has nothing to show.
        #expect(tabs { $0.dropdownCustomization = customization() } == [.menuBar, .dropdown])
    }

    /// A shortcut the module's dropdown opens with has no Dropdown tab to be on.
    @Test func shortcutsAreAmongTheOptions() {
        #expect(tabs { _ in } == [.menuBar, .options])
        #expect(
            tabs {
                $0.dropdownCustomization = customization()
                $0.shortcuts = [FeatureShortcut(id: "mute", title: "Mic Mute") {}]
            } == [.menuBar, .dropdown, .options])
    }

    @Test func eachTabShowsItsOwnRows() throws {
        let feature = PageFeature<AlphaID>()
        feature.dropdownCustomization = customization()
        feature.rules = ["one": Self.rule]
        for tab in SettingsTab.allCases { feature.rows[tab] = "\(tab.rawValue) row" }
        let model = makeModel([feature])
        for tab in SettingsTab.allCases {
            let texts = try texts(on: tab, of: model)
            for other in SettingsTab.allCases {
                #expect(texts.contains("\(other.rawValue) row") == (other == tab))
            }
        }
        // The page's own parts.
        #expect(try texts(on: .dropdown, of: model).contains("Drag to reorder. The preview follows."))
        #expect(try texts(on: .alerts, of: model).contains("Turn red past a limit"))
    }

    @Test func aColourOfTheDropdownIsPickedAndPutBack() throws {
        let feature = PageFeature<AlphaID>()
        let customization = DropdownCustomization(
            featureID: AlphaID.id, sections: [DropdownSection(id: "graph", title: "Graph")],
            colorWells: [DropdownColorWell(id: "user", title: "User", defaultColor: .blue)], settings: settings)
        feature.dropdownCustomization = customization
        let model = makeModel([feature])
        try onPage(.dropdown, of: model) { view in
            let well = try #require(view.firstColorWell)
            #expect(well.accessibilityLabel() == "User")
            well.pick(NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
            #expect(customization.palette.overrides["user"]?.hex == "#00FF00FF")
            well.pick(.clear)
            #expect(customization.isStandard)
            #expect(settings.dropdownColor(featureID: AlphaID.id, wellID: "user") == nil)
        }
    }

    /// 1.7.0 asked for them once per item, so Sound's showed twice.
    @Test func theOptionsOfAModuleWithTwoItemsShowOnce() throws {
        let feature = PageFeature<AlphaID>()
        feature.itemIDs = ["volume", "mic"]
        feature.settingsView = AnyView(Text(verbatim: "Old row"))
        let model = makeModel([feature])
        #expect(try texts(on: .options, of: model).filter { $0 == "Old row" }.count == 1)
        #expect(try !texts(on: .menuBar, of: model).contains("Old row"))
    }

    /// Two items can share one limit, which is then listed once.
    @Test func aSharedLimitIsListedOnce() {
        let feature = PageFeature<AlphaID>()
        feature.itemIDs = ["one", "two", "three"]
        feature.rules = ["one": Self.rule, "two": Self.rule, "three": Self.rule]
        feature.sharedLimits = ["two": "one"]
        let model = makeModel([feature])
        #expect(model.limits(of: model.modules[0]).map(\.item.id) == ["one", "three"])
    }

    // MARK: - What the tabs change

    @Test func theAlertsTabSavesEachPartOfALimit() throws {
        let feature = PageFeature<AlphaID>()
        feature.rules = ["one": Self.rule]
        let model = makeModel([feature])
        try onPage(.alerts, of: model) { view in
            let page = AccessibilityElement(of: view)
            let switches = page.all.filter { $0.role == NSAccessibility.Role.checkBox.rawValue }
            try #require(switches.count == 2)
            switches[0].press()
            #expect(!settings.warningEnabled(itemID: "one", default: true))
            #expect(!settings.alertEnabled(itemID: "one"))
            switches[1].press()
            #expect(settings.alertEnabled(itemID: "one"))
            try #require(page.first(.slider, label: "Limit")).increment()
            #expect(settings.warningThreshold(itemID: "one", rule: Self.rule) > 0.9)
        }
    }

    /// As on the boards, and in 1.7.0.
    @Test func theNamesOfHiddenSectionsAreGrey() throws {
        let feature = PageFeature<AlphaID>()
        let customization = customization()
        feature.dropdownCustomization = customization
        let model = makeModel([feature])
        let shown = try darkestPoint(ofSectionRow: 0, model)
        customization.setShown(false, sectionID: "graph")
        #expect(try darkestPoint(ofSectionRow: 0, model) > shown + 0.2)
        #expect(try abs(darkestPoint(ofSectionRow: 1, model) - shown) < 0.05)
    }

    /// The brightness of the darkest point of a section's name on the Dropdown tab, 0 for black.
    private func darkestPoint(ofSectionRow row: Int, _ model: SettingsModel) throws -> Double {
        try onPage(.dropdown, of: model) { view in
            let switches = AccessibilityElement(of: view).all.filter {
                $0.role == NSAccessibility.Role.checkBox.rawValue
            }
            let window = try #require(view.window)
            let middle = window.convertFromScreen(try #require(switches.dropFirst(row).first).frame).midY
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let scale = Double(image.pixelsWide) / view.bounds.width
            var darkest = 1.0
            // The name, between the handle and the switch.
            for column in 60..<130 {
                for line in -8..<8 {
                    let color = image.colorAt(
                        x: Int(Double(column) * scale), y: Int((view.bounds.height - middle + Double(line)) * scale))
                    darkest = min(darkest, Double(color?.usingColorSpace(.sRGB)?.brightnessComponent ?? 1))
                }
            }
            return darkest
        }
    }

    /// The toolbar asks which tabs there are. Asking the module for its rows then, with live readings
    /// on them, would redraw the whole window at each reading.
    @Test func askingForTheTabsReadsNothingOfTheModule() {
        let feature = PageFeature<AlphaID>()
        let live = LiveRows()
        feature.makeSettingsView = { live.reading > 0 ? AnyView(Text(verbatim: "Row")) : nil }
        let model = makeModel([feature])
        let module = model.modules[0]
        nonisolated(unsafe) var isRedrawn = false
        withObservationTracking {
            #expect(model.tabs(of: module) == [.menuBar, .options])
            #expect(model.openTab(of: module) == .menuBar)
        } onChange: {
            isRedrawn = true
        }
        live.reading += 1
        #expect(!isRedrawn)
    }

    // MARK: - Getting there

    @Test func theSidebarHasItsOwnOrder() {
        #expect(
            SettingsModel.sidebarOrder == [
                "cpu", "gpu", "memory", "disk", "sensors", "network", "battery", "bluetooth", "clock", "sound",
                "keepAwake",
            ])
        let model = makeModel([PageFeature<AlphaID>(), PageFeature<SoundID>(), PageFeature<CPUID>()])
        #expect(model.sidebarModules.map(\.id) == ["cpu", "sound", "alpha"])
        // The menu bar's is untouched.
        #expect(model.modules.map(\.id) == ["alpha", "sound", "cpu"])
    }

    @Test func openingATabGoesThereOrToTheFirstOne() {
        let feature = PageFeature<AlphaID>()
        feature.dropdownCustomization = customization()
        feature.rules = ["one": Self.rule]
        let model = makeModel([feature, PageFeature<BetaID>()])
        let (alpha, beta) = (model.modules[0], model.modules[1])
        model.open(.module(AlphaID.id, .alerts))
        #expect(model.openTab(of: alpha) == .alerts)
        // Going through the modules stays on Alerts, where there is one.
        model.show(.module(BetaID.id))
        #expect(model.openTab(of: beta) == .menuBar)
        model.show(.module(AlphaID.id))
        #expect(model.openTab(of: alpha) == .alerts)
        model.show(.general)
        #expect(model.destination == .general)
        model.show(.module(AlphaID.id))
        #expect(model.openTab(of: alpha) == .menuBar)
    }

    // MARK: - Shortcuts

    @Test func aTakenShortcutSaysWhatUsesIt() {
        let feature = PageFeature<AlphaID>()
        feature.shortcuts = [FeatureShortcut(id: "mute", title: "Mic Mute") {}]
        let model = makeModel([feature])
        let keys = Hotkey(carbonKeyCode: 46, carbonModifiers: 2048)
        #expect(
            model.shortcutIsTaken(keys, by: "dropdown.alpha") == "\(keys.displayText) already opens the alpha dropdown."
        )
        #expect(model.shortcutIsTaken(keys, by: "mute") == "\(keys.displayText) is already the shortcut for Mic Mute.")
    }

    // MARK: - Helpers

    private static let rule = WarningRule(
        comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: true)

    /// Every text on the tab of the first module's page.
    private func texts(on tab: SettingsTab, of model: SettingsModel) throws -> [String] {
        try onPage(tab, of: model) { view in
            AccessibilityElement(of: view).all.flatMap { [$0.text, $0.label] }.filter { !$0.isEmpty }
        }
    }

    /// Runs `body` with the first module's page, open at `tab`.
    private func onPage<Result>(
        _ tab: SettingsTab, of model: SettingsModel, _ body: (NSView) throws -> Result
    ) rethrows -> Result {
        let module = model.modules[0]
        model.destination = .module(module.id, tab)
        let hotkeys = DropdownHotkeys(featureIDs: [module.id], store: MemoryHotkeyStore(), setActions: { _ in })
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 686, height: 588), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = NSHostingView(
            rootView: ModuleSettingsPane(model: model, module: module)
                .environment(hotkeys)
                .environment(AlertPermission(provider: FakeAlertNotifier())))
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return try body(view)
    }
}

/// Something a module's rows show that changes all the time.
@MainActor @Observable
private final class LiveRows {
    var reading = 1
}

private enum SoundID: CombinedTestID {
    static let id: FeatureID = "sound"
}

private enum CPUID: CombinedTestID {
    static let id: FeatureID = "cpu"
}

/// A module whose page is what a test makes it; its items are "one" unless told otherwise.
@MainActor
private final class PageFeature<ID: CombinedTestID>: Feature {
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
                tint: .gray, defaultEnabled: true, warningRule: rules[id], warningSettingsID: sharedLimits[id],
                reading: { MenuBarReading(valueText: "1", fraction: 0.1, warningValue: nil) })
        }
    }

    func settingsSections(in tab: SettingsTab) -> AnyView? {
        rows[tab].map { text in AnyView(Section { Text(verbatim: text) }) }
    }

    var detailView: AnyView { AnyView(Color.clear.frame(width: 320, height: 40)) }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
