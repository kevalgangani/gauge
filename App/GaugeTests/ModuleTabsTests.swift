import AppKit
import GaugeCore
import GaugeFeatures
import GaugeUI
import HotkeyKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins which tabs a module's page has, what is on them, and how Settings gets to one.
@MainActor
@Suite(.serialized)
final class ModuleTabsTests: ModulePageTests {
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
        #expect(try texts(on: .alerts, of: model).contains("Turn red above a limit"))
    }

    @Test func aColourOfTheDropdownIsPickedAndPutBack() throws {
        let feature = PageFeature<AlphaID>()
        let customization = DropdownCustomization(
            featureID: AlphaID.id, sections: [DropdownSection(id: "graph", title: "Graph")],
            colorWells: [DropdownColorWell(id: "user", title: "User", defaultColor: .blue)], settings: settings,
            present: { [] })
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
        feature.rows[.options] = "Its options"
        let model = makeModel([feature])
        #expect(try texts(on: .options, of: model).filter { $0 == "Its options" }.count == 1)
        #expect(try !texts(on: .menuBar, of: model).contains("Its options"))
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

    /// The limit of all Bluetooth devices isn't any one device's, so the module shows it itself.
    @Test func aLimitOfNoItemIsLeftToTheModule() throws {
        let feature = PageFeature<AlphaID>()
        feature.dropdownCustomization = customization()
        feature.itemIDs = ["one", "two"]
        feature.rules = ["one": Self.rule, "two": Self.rule]
        feature.sharedLimits = ["one": "every", "two": "every"]
        feature.rows[.alerts] = "Every item"
        let model = makeModel([feature])
        #expect(model.limits(of: model.modules[0]).isEmpty)
        #expect(model.tabs(of: model.modules[0]) == [.menuBar, .dropdown, .alerts])
        let texts = try texts(on: .alerts, of: model)
        #expect(texts.contains("Every item"))
        #expect(!texts.contains("Turn red above a limit"))
    }

    /// The menu bar has the filled symbols of these two.
    @Test func everyTileIsOutlined() {
        let model = makeModel(FeatureRegistry.makeAll(migrating: defaults))
        let symbols = model.modules.map { SettingsPageAppearance.module($0.feature).symbolName }
        #expect(symbols.contains("speaker.wave.2") && symbols.contains("cup.and.saucer"), "\(symbols)")
        #expect(!symbols.contains { $0.hasSuffix(".fill") }, "\(symbols)")
    }

    /// The modules the redesign adds, as the boards have them, whatever this Mac has connected.
    @Test func theNewModulesArePlacedAndSplitAsDrawn() throws {
        let model = makeModel(FeatureRegistry.makeAll(migrating: defaults))
        let ids = model.sidebarModules.map(\.id)
        // A Mac whose GPU says nothing (a virtual one) has no GPU module.
        if ids.contains("gpu") { #expect(ids.prefix(3) == ["cpu", "gpu", "memory"]) }
        #expect(ids.suffix(4) == ["bluetooth", "clock", "sound", "keepAwake"])

        let tints: [FeatureID: Color] = ["gpu": .purple, "bluetooth": .blue, "clock": .red]
        for module in model.modules {
            guard let tint = tints[module.id] else { continue }
            let page = SettingsPageAppearance.module(module.feature)
            #expect(page.symbolName == "gauge.\(module.id.rawValue)" && page.tint == tint, "\(module.id)")
            #expect(
                model.tabs(of: module) == [.menuBar, .dropdown, module.id == "clock" ? .options : .alerts],
                "\(module.id)")
            #expect(model.isModuleEnabled(module.id) == (module.id != "clock"))
        }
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
}
