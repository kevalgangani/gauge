import GaugeCore
import GaugeUI
import SwiftUI
import Testing

/// A module with the given items, each reading `value`.
@MainActor private final class CombinedFeature: Feature {
    static let id: FeatureID = "first"
    static let displayName: LocalizedStringResource = "First"
    static let symbolName = "circle"
    let itemIDs: [String]
    let absent: Set<String>
    var value = "5%"

    let off: Set<String>

    init(_ itemIDs: [String], absent: Set<String> = [], off: Set<String> = []) {
        self.itemIDs = itemIDs
        self.absent = absent
        self.off = off
    }

    var isAvailable: Bool { true }
    var menuBarItems: [MenuBarItem] {
        itemIDs.map { id in
            MenuBarItem(
                id: id, title: "\(id.uppercased())", caption: "C", symbolName: "circle", tint: .gray,
                defaultEnabled: !off.contains(id), supportedStyles: [.value, .graph], isPresent: !absent.contains(id),
                reading: { [value] in MenuBarReading(valueText: value, fraction: 0.05, warningValue: nil) })
        }
    }
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}

@MainActor private final class SecondFeature: Feature {
    static let id: FeatureID = "second"
    static let displayName: LocalizedStringResource = "Second"
    static let symbolName = "square"
    var isAvailable: Bool { true }
    var menuBarItems: [MenuBarItem] {
        let item = MenuBarItem(
            id: "net", title: "NET", caption: "N", symbolName: "square", tint: .gray, defaultEnabled: true,
            reading: { MenuBarReading(valueText: "1 KB/s", fraction: nil, warningValue: nil) })
        return [item]
    }
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}

@Suite @MainActor struct CombinedLayoutTests {
    private let features: [any Feature] = [CombinedFeature(["a", "b"], absent: ["b"]), SecondFeature()]

    @Test func presentItemsOfModulesThatAreOnCanBeAdded() throws {
        let (d, name) = try testDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        let all = CombinedLayout.addableItems(features: features, settings: s)
        #expect(all.map { $0.items.map(\.id) } == [["a"], ["net"]])
        s.setModuleEnabled(false, SecondFeature.id)
        #expect(CombinedLayout.addableItems(features: features, settings: s).map { $0.items.map(\.id) } == [["a"]])
    }

    /// Settings lists an absent reading, so it can be removed; the menu bar doesn't draw it.
    @Test func readingsIncludeTheAbsentOnesTheLabelLeavesOut() throws {
        let (d, name) = try testDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        s.combinedEntries = ["b", "gone", "a"].map { CombinedEntry(templateID: $0, style: .value) }
        #expect(CombinedLayout.readings(features: features, settings: s).map(\.id) == ["b:value", "a:value"])
        #expect(CombinedLayout.labelEntries(features: features, settings: s).map(\.id) == ["a:value"])
    }

    @Test func aChangedStyleTakesTheLookAlong() throws {
        let (d, name) = try testDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        s.setCombinedShowValue(true, entryID: "a:graph")
        s.setCombinedAppearance(MenuBarAppearance(graphWidth: .wide), entryID: "a:graph")
        s.moveCombinedEntrySettings(from: "a:graph", to: "a:graph")
        #expect(s.combinedShowValue(entryID: "a:graph"))
        s.moveCombinedEntrySettings(from: "a:graph", to: "a:ring")
        #expect(s.combinedShowValue(entryID: "a:ring"))
        #expect(s.combinedAppearance(entryID: "a:ring").graphWidth == .wide)
        #expect(!s.combinedShowValue(entryID: "a:graph"))
        #expect(s.combinedAppearance(entryID: "a:graph") == .standard)
    }

    @Test func labelShowsSavedEntriesOfModulesThatAreOnAndItemsThatArePresent() throws {
        let (d, name) = try testDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        s.isCombinedEnabled = true
        s.combinedEntries = [
            CombinedEntry(templateID: "net", style: .graph), CombinedEntry(templateID: "a", style: .ring),
            CombinedEntry(templateID: "b", style: .value), CombinedEntry(templateID: "gone", style: .value),
        ]
        s.setCombinedShowValue(true, entryID: "net:graph")
        let entries = CombinedLayout.labelEntries(features: features, settings: s)
        #expect(entries.map(\.id) == ["net:graph", "a:ring"])
        #expect(entries[0].options.style == .graph && entries[0].options.showValue)
        // Ring isn't one of a's styles: its default is drawn.
        #expect(entries[1].options.style == .value)
        s.setModuleEnabled(false, SecondFeature.id)
        #expect(CombinedLayout.labelEntries(features: features, settings: s).map(\.id) == ["a:ring"])
    }

    @Test func spokenValueJoinsEachEntry() throws {
        let (d, name) = try testDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        s.combinedEntries = [
            CombinedEntry(templateID: "a", style: .value), CombinedEntry(templateID: "net", style: .value),
        ]
        let entries = CombinedLayout.labelEntries(features: features, settings: s)
        #expect(CombinedLayout.accessibilityValue(entries) == "A 5%, NET 1 KB/s")
    }

    @Test func featuresRunForTheLabelAndTheDropdownOnlyWhileOn() throws {
        let (d, name) = try testDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        s.combinedEntries = [CombinedEntry(templateID: "a", style: .value)]
        #expect(CombinedLayout.featureIDsToRun(features: features, settings: s).isEmpty)
        s.isCombinedEnabled = true
        #expect(CombinedLayout.featureIDsToRun(features: features, settings: s) == ["first"])
        s.combinedDropdownModules = ["second"]
        #expect(CombinedLayout.featureIDsToRun(features: features, settings: s) == ["first", "second"])
        s.setModuleEnabled(false, CombinedFeature.id)
        #expect(CombinedLayout.featureIDsToRun(features: features, settings: s) == ["second"])
    }

    @Test func dropdownDefaultsToTheModulesOfTheEntriesInOrder() throws {
        let (d, name) = try testDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        s.combinedEntries = [
            CombinedEntry(templateID: "net", style: .value), CombinedEntry(templateID: "a", style: .value),
            CombinedEntry(templateID: "net", style: .graph),
        ]
        #expect(CombinedLayout.dropdownModuleIDs(features: features, settings: s) == ["second", "first"])
        s.combinedDropdownModules = ["first", "missing"]
        #expect(CombinedLayout.dropdownFeatures(features: features, settings: s).map(\.featureID) == ["first"])
        s.setModuleEnabled(false, CombinedFeature.id)
        #expect(CombinedLayout.dropdownFeatures(features: features, settings: s).isEmpty)
    }

    @Test func theMenuBarListsCombinedOnlyWhileItIsOn() throws {
        let (d, name) = try testDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        #expect(!MenuBarLayout.instances(features: features, settings: s).contains { $0.isCombined })
        s.isCombinedEnabled = true
        s.menuBarOrder = ["combined", "net"]
        var instances = MenuBarLayout.instances(features: features, settings: s)
        #expect(instances.first?.id == "combined")
        #expect(instances.first?.isCombined == true && instances.first?.isSpacer == false)
        // Nothing to draw yet: listed, not shown.
        #expect(instances.first?.isShown == false)
        s.combinedEntries = [CombinedEntry(templateID: "a", style: .value)]
        instances = MenuBarLayout.instances(features: features, settings: s)
        #expect(instances.first?.isShown == true)
    }

    /// Regression: Combined turned on with no readings was on but missing from the menu bar.
    @Test func starterEntriesAreTheFirstPresentItemOfEachModuleThatIsOn() throws {
        let (d, name) = try testDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        let starters = CombinedLayout.starterEntries(features: features, settings: s)
        #expect(starters.map(\.id) == ["a:value", "net:value"])
        s.combinedEntries = starters
        s.isCombinedEnabled = true
        #expect(MenuBarLayout.instances(features: features, settings: s).contains { $0.isCombined && $0.isShown })
        // An absent item is skipped for the module's next one; a module that is off adds none.
        let absentFirst: [any Feature] = [CombinedFeature(["a", "b"], absent: ["a"]), SecondFeature()]
        let skipped = CombinedLayout.starterEntries(features: absentFirst, settings: s)
        #expect(skipped.map(\.id) == ["b:value", "net:value"])
        s.setModuleEnabled(false, SecondFeature.id)
        #expect(CombinedLayout.starterEntries(features: features, settings: s).map(\.id) == ["a:value"])
        s.setModuleEnabled(false, CombinedFeature.id)
        #expect(CombinedLayout.starterEntries(features: features, settings: s).isEmpty)
    }

    /// An item the menu bar doesn't show by default, such as the GPU, isn't a starter, unless
    /// there is nothing else to draw.
    @Test func starterEntriesAreItemsShownByDefault() throws {
        let (d, name) = try testDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        let gpuLike: [any Feature] = [CombinedFeature(["a", "b"], off: ["a", "b"]), SecondFeature()]
        #expect(CombinedLayout.starterEntries(features: gpuLike, settings: s).map(\.id) == ["net:value"])
        let secondItem: [any Feature] = [CombinedFeature(["a", "b"], off: ["a"])]
        #expect(CombinedLayout.starterEntries(features: secondItem, settings: s).map(\.id) == ["b:value"])
        let allOff: [any Feature] = [CombinedFeature(["a", "b"], off: ["a", "b"])]
        #expect(CombinedLayout.starterEntries(features: allOff, settings: s).map(\.id) == ["a:value"])
    }

    @Test func starterEntriesStopAtTheLimit() throws {
        let (d, name) = try testDefaults()
        defer { d.removePersistentDomain(forName: name) }
        let s = SettingsStore(defaults: d)
        let many: [any Feature] = Array(repeating: SecondFeature(), count: CombinedLayout.starterLimit + 2)
        #expect(CombinedLayout.starterEntries(features: many, settings: s).count == CombinedLayout.starterLimit)
    }

    @Test func theSummaryIsTheFirstShownSection() {
        #expect(DropdownSummary.tiles(["graph", "cores"], isSummary: true) == ["graph"])
        #expect(DropdownSummary.tiles(["graph", "cores"], isSummary: false) == ["graph", "cores"])
        #expect(DropdownSummary.tiles([String](), isSummary: true).isEmpty)
    }
}
