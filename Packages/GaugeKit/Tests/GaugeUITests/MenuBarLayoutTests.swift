import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

/// A feature showing the given items; `present` lists the ones that are here now.
@MainActor private final class LayoutFeature: Feature {
    static let id: FeatureID = "layout"
    static let displayName: LocalizedStringResource = "Layout"
    static let symbolName = "circle"
    let itemIDs: [String]
    let absent: Set<String>
    let isAvailable: Bool

    init(_ itemIDs: [String], absent: Set<String> = [], isAvailable: Bool = true) {
        self.itemIDs = itemIDs
        self.absent = absent
        self.isAvailable = isAvailable
    }

    var menuBarItems: [MenuBarItem] {
        itemIDs.map { id in
            MenuBarItem(
                id: id, title: "Item", caption: "Item", symbolName: "circle", tint: .gray, defaultEnabled: true,
                isPresent: !absent.contains(id),
                reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        }
    }

    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}

/// A second feature type, so modules can be told apart by id.
@MainActor private final class OtherFeature: Feature {
    static let id: FeatureID = "other"
    static let displayName: LocalizedStringResource = "Other"
    static let symbolName = "square"
    var isAvailable: Bool { true }
    var menuBarItems: [MenuBarItem] {
        let item = MenuBarItem(
            id: "net", title: "Net", caption: "Net", symbolName: "square", tint: .gray, defaultEnabled: true,
            reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        return [item]
    }
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}

@Suite @MainActor struct MenuBarLayoutTests {
    /// Choices that aren't saved yet show the menu bar they would make, and save nothing.
    @Test func choicesShowTheMenuBarTheyWouldMake() throws {
        let (d, name) = try testDefaults()
        let settings = SettingsStore(defaults: d)
        settings.setInstanceIDs(["b", "b#2"], templateID: "b")
        settings.setEnabled(false, itemID: "b")
        settings.setModuleEnabled(false, "other")
        settings.menuBarOrder = ["net", "b#2", "a", "b"]
        let features: [any Feature] = [LayoutFeature(["a", "b", "c"]), OtherFeature()]
        let saved = NSDictionary(dictionary: d.persistentDomain(forName: name) ?? [:])
        let shown = { (choices: MenuBarChoices) in
            MenuBarLayout.instances(features: features, settings: settings, choosing: choices)
                .filter(\.isShown).map(\.id)
        }
        #expect(shown(MenuBarChoices()) == ["a", "c"])
        var choices = MenuBarChoices()
        choices.items = ["b": true, "c": false]
        choices.modules = ["other": true]
        // With both of the instances it had, in their places.
        #expect(shown(choices) == ["net", "b#2", "a", "b"])
        choices.isCombinedOn = true
        #expect(shown(choices).last == "combined")
        let readings = CombinedLayout.labelEntries(features: features, settings: settings, choosing: choices)
        #expect(readings.map(\.item.id) == ["a", "net"])
        #expect(CombinedLayout.labelEntries(features: features, settings: settings).isEmpty)
        #expect(!saved.allKeys.isEmpty)
        #expect(saved.isEqual(to: d.persistentDomain(forName: name) ?? [:]))
    }

    @Test func oneInstancePerItemInFeatureOrderUntilChanged() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        let instances = MenuBarLayout.instances(features: [LayoutFeature(["a", "b"]), OtherFeature()], settings: s)
        #expect(instances.map(\.id) == ["a", "b", "net"])
        #expect(instances.allSatisfy { $0.isShown })
        #expect(instances.map(\.templateID) == ["a", "b", "net"])
    }

    /// Settings saved before instances: the same single items in the same order.
    @Test func earlierSettingsKeepTheirItemsAndOrder() throws {
        let (d, _) = try testDefaults()
        d.set(true, forKey: "item.a.enabled")
        d.set("graph", forKey: "item.a.style")
        d.set(false, forKey: "item.b.enabled")
        d.set(["net", "a"], forKey: "menuBar.order")
        let s = SettingsStore(defaults: d)
        let features: [any Feature] = [LayoutFeature(["a", "b"]), OtherFeature()]
        let instances = MenuBarLayout.instances(features: features, settings: s)
        #expect(instances.map(\.id) == ["net", "a"])
        let a = try #require(instances.last?.item)
        #expect(a.options(in: s, instanceID: "a").style == .graph)
    }

    @Test func extraInstancesAndSpacersFollowTheSavedOrder() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        s.setInstanceIDs(["a", "a#2"], templateID: "a")
        s.spacerIDs = ["spacer"]
        s.menuBarOrder = ["a#2", "spacer", "net", "a"]
        let instances = MenuBarLayout.instances(features: [LayoutFeature(["a"]), OtherFeature()], settings: s)
        #expect(instances.map(\.id) == ["a#2", "spacer", "net", "a"])
        #expect(instances[1].isSpacer && instances[1].item == nil)
        #expect(instances[0].templateID == "a")
    }

    /// A module that is off keeps its instances in the list, not shown.
    @Test func instancesOfAModuleThatIsOffAreNotShown() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        s.setModuleEnabled(false, OtherFeature.id)
        let instances = MenuBarLayout.instances(features: [LayoutFeature(["a"]), OtherFeature()], settings: s)
        #expect(instances.map(\.id) == ["a", "net"])
        #expect(instances.map(\.isShown) == [true, false])
    }

    @Test func absentItemsAndUnavailableFeatures() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        let features: [any Feature] = [
            LayoutFeature(["a", "device"], absent: ["device"]), LayoutFeature(["gone"], isAvailable: false),
        ]
        let instances = MenuBarLayout.instances(features: features, settings: s)
        #expect(instances.map(\.id) == ["a", "device"])
        #expect(instances.map(\.isShown) == [true, false])
    }

    @Test func eachInstanceHasItsOwnStyleAndSharesTheWarning() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        let rule = WarningRule(
            comparison: .above, range: 0...1, step: 0.1, defaultThreshold: 0.5, defaultEnabled: false)
        let item = MenuBarItem.fixture(id: "a", warningRule: rule)
        s.setStyle(.ring, itemID: "a#2")
        s.setAppearance(MenuBarAppearance(graphWidth: .wide), itemID: "a#2")
        s.setWarningEnabled(true, itemID: "a")
        let second = item.options(in: s, instanceID: "a#2")
        #expect(second.style == .ring && second.appearance.graphWidth == .wide && second.warningEnabled)
        #expect(item.options(in: s, instanceID: "a").style == .value)
        #expect(item.options(in: s) == item.options(in: s, instanceID: "a"))
    }
}
