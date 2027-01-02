import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins the Combined page: the readings it lists and offers, their styles, looks and order, and
/// the modules its dropdown stacks.
@MainActor
@Suite(.showsNothing, .serialized)
final class CombinedSettingsTests {
    private let defaults = TestDefaults().defaults
    private let settings: SettingsStore
    private let alpha = CombinedTestFeature<AlphaID>(itemIDs: ["a1", "a2"])
    private let beta = CombinedTestFeature<BetaID>(itemIDs: ["b1"])

    init() {
        settings = SettingsStore(defaults: defaults)
    }

    private var features: [any Feature] { [alpha, beta] }

    private func controller() -> StatusBarController {
        StatusBarController(
            features: features, settings: settings, sampler: Sampler(), activator: QuietActivator())
    }

    private func item(_ id: String) throws -> MenuBarItem {
        try #require(features.flatMap(\.menuBarItems).first { $0.id == id })
    }

    @Test func addsRemovesAndReordersReadings() throws {
        let model = CombinedSettingsModel(features: features, settings: settings)
        var changes = 0
        model.onChange = { changes += 1 }
        #expect(!model.isEnabled && model.readings.isEmpty)
        #expect(model.addable.map(\.id) == ["alpha", "beta"])
        #expect(model.addable.map { $0.items.map(\.id) } == [["a1", "a2"], ["b1"]])
        model.add(try item("b1"))
        model.add(try item("a2"))
        // Only what is chosen is listed.
        #expect(model.readings.map(\.entryID) == ["b1:value", "a2:value"])
        #expect(model.isShown(itemID: "b1") && !model.isShown(itemID: "a1"))
        model.moveReading(model.readings[1].id, to: 0)
        #expect(model.readings.map(\.entryID) == ["a2:value", "b1:value"])
        model.setAppearance(MenuBarAppearance(graphWidth: .wide), entryID: "b1:value")
        #expect(model.options(entryID: "b1:value")?.appearance.graphWidth == .wide)
        model.remove(model.readings[1])
        #expect(model.readings.map(\.entryID) == ["a2:value"])
        #expect(settings.combinedAppearance(entryID: "b1:value") == .standard)
        model.setEnabled(true)
        #expect(changes == 6)
        let reread = CombinedSettingsModel(features: features, settings: SettingsStore(defaults: defaults))
        #expect(reread.isEnabled && reread.readings.map(\.entryID) == ["a2:value"])
    }

    @Test func changingAStyleKeepsThePlaceTheLookAndTheRow() throws {
        let model = CombinedSettingsModel(features: features, settings: settings)
        for id in ["a1", "b1", "a2"] { model.add(try item(id)) }
        let look = MenuBarAppearance(color: RGBAColor(red: 1, green: 0, blue: 0))
        model.setAppearance(look, entryID: "b1:value")
        let rows = model.readings.map(\.id)
        model.setChoice(StyleChoice(itemID: "b1", style: .graph, name: "Graph"), of: model.readings[1])
        #expect(model.readings.map(\.entryID) == ["a1:value", "b1:graph", "a2:value"])
        #expect(model.readings.map(\.id) == rows)
        #expect(model.options(entryID: "b1:graph")?.appearance == look)
        #expect(settings.combinedAppearance(entryID: "b1:value") == .standard)
        // A new reading in the old style is a row of its own.
        model.add(try item("b1"))
        #expect(model.readings.map(\.entryID) == ["a1:value", "b1:graph", "a2:value", "b1:value"])
        #expect(Set(model.readings.map(\.id)).count == 4)
    }

    /// One item can show in two styles, but not twice in the same one.
    @Test func twoReadingsOfOneItemNeverShareAStyle() throws {
        let model = CombinedSettingsModel(features: features, settings: settings)
        let cpu = try item("a1")
        #expect(model.nextChoice(for: cpu)?.style == .value)
        let first = model.add(cpu)
        #expect(model.readings[0].id == first)
        #expect(model.readings[0].choices.all.map(\.style) == [.value, .graph])
        #expect(model.nextChoice(for: cpu)?.style == .graph)
        #expect(model.add(cpu) == model.readings[1].id)
        #expect(model.readings.map(\.entryID) == ["a1:value", "a1:graph"])
        #expect(model.readings.map(\.unavailable) == [["a1:graph"], ["a1:value"]])
        #expect(model.nextChoice(for: cpu) == nil)
        #expect(model.add(cpu) == nil)
        model.setChoice(StyleChoice(itemID: "a1", style: .graph, name: "Graph"), of: model.readings[0])
        #expect(model.readings.map(\.entryID) == ["a1:value", "a1:graph"])
        model.remove(model.readings[0])
        #expect(model.readings[0].unavailable.isEmpty)
    }

    /// "Used and Free" is a style of Memory here too: picked and offered with Memory's own.
    @Test func theStylesOfAnItemPresentedUnderAnotherAreOffered() throws {
        beta.itemIDs = ["b1", "b1.pair"]
        beta.presentedUnder = ["b1.pair": "b1"]
        let model = CombinedSettingsModel(features: features, settings: settings)
        #expect(model.addable.map { $0.items.map(\.id) } == [["a1", "a2"], ["b1"]])
        model.add(try item("b1"))
        let look = MenuBarAppearance(color: RGBAColor(red: 1, green: 0, blue: 0))
        model.setAppearance(look, entryID: "b1:value")
        let row = model.readings[0].id
        #expect(model.readings[0].choices.all.map(\.id) == ["b1:value", "b1:graph", "b1.pair:value", "b1.pair:graph"])
        model.setChoice(StyleChoice(itemID: "b1.pair", style: .graph, name: "Two"), of: model.readings[0])
        #expect(model.readings.map(\.entryID) == ["b1.pair:graph"])
        #expect(model.readings[0].id == row)
        #expect(model.options(entryID: "b1.pair:graph")?.appearance == look)
        #expect(model.isShown(itemID: "b1"))
        for _ in 0..<3 { model.add(try item("b1")) }
        #expect(model.readings.map(\.entryID) == ["b1.pair:graph", "b1:value", "b1:graph", "b1.pair:value"])
        #expect(model.add(try item("b1")) == nil)
    }

    /// Settings saved by the old page, with several styles of one item, open unchanged.
    @Test func readingsSavedBeforeTheShortListAreAllListed() {
        let saved = [
            CombinedEntry(templateID: "b1", style: .graph), CombinedEntry(templateID: "a1", style: .graph),
            CombinedEntry(templateID: "a1", style: .value),
            // A style the item doesn't have draws its default; it was drawn but not listed before.
            CombinedEntry(templateID: "a2", style: .ring), CombinedEntry(templateID: "gone", style: .value),
        ]
        settings.combinedEntries = saved
        let model = CombinedSettingsModel(features: features, settings: settings)
        #expect(model.readings.map(\.entryID) == ["b1:graph", "a1:graph", "a1:value", "a2:ring"])
        #expect(model.readings.map(\.entryID) == model.labelEntries.map(\.id))
        #expect(model.readings[3].choice?.style == .value)
        #expect(settings.combinedEntries == saved)
        model.setChoice(StyleChoice(itemID: "a2", style: .graph, name: "Graph"), of: model.readings[3])
        #expect(model.readings.map(\.entryID) == ["b1:graph", "a1:graph", "a1:value", "a2:graph"])
    }

    /// Moving a row must not shuffle the saved readings of a module that is off.
    @Test func reorderingKeepsTheReadingsOfModulesThatAreOffInPlace() throws {
        settings.combinedEntries = ["a1", "b1", "a2"].map { CombinedEntry(templateID: $0, style: .value) }
        settings.setModuleEnabled(false, BetaID.id)
        let model = CombinedSettingsModel(features: features, settings: settings)
        #expect(model.readings.map(\.entryID) == ["a1:value", "a2:value"])
        #expect(model.addable.map(\.id) == ["alpha"])
        model.moveReading(model.readings[0].id, to: 1)
        #expect(settings.combinedEntries.map(\.id) == ["a2:value", "b1:value", "a1:value"])
    }

    /// An ejected disk's reading isn't drawn or offered, but stays listed so it can be removed.
    @Test func aReadingThatIsAbsentIsListedButNotDrawnOrOffered() throws {
        settings.combinedEntries = ["a1", "b1"].map { CombinedEntry(templateID: $0, style: .value) }
        beta.isPresent = false
        let model = CombinedSettingsModel(features: features, settings: settings)
        #expect(model.readings.map(\.entryID) == ["a1:value", "b1:value"])
        #expect(model.labelEntries.map(\.id) == ["a1:value"])
        #expect(model.addable.map(\.id) == ["alpha"])
        model.remove(model.readings[1])
        #expect(settings.combinedEntries.map(\.id) == ["a1:value"])
    }

    @Test func thePageRendersWithNoReadingsAndWithEveryKindOfRow() throws {
        let page = SettingsModel(
            features: features, settings: settings, sampler: Sampler(), controller: controller(),
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        func height() -> CGFloat {
            let form = Form { CombinedReadingsSection(model: page) }.formStyle(.grouped).frame(width: 560)
            let host = NSHostingView(rootView: form)
            host.layoutSubtreeIfNeeded()
            return host.fittingSize.height
        }
        #expect(height() > 0)
        page.combined.add(try item("a1"))
        page.combined.add(try item("b1"))
        #expect(height() > 0)
        #expect(page.combined.readings.count == 2)
    }

    @Test func aModuleThatIsOffIsLeftOutButKeepsItsReadings() throws {
        let model = CombinedSettingsModel(features: features, settings: settings)
        model.add(try item("a1"))
        model.add(try item("b1"))
        settings.setModuleEnabled(false, AlphaID.id)
        model.reload()
        #expect(model.readings.map(\.entryID) == ["b1:value"])
        #expect(!model.addable.contains { $0.feature === alpha })
        #expect(model.dropdownIDs == [BetaID.id])
        #expect(model.labelEntries.map(\.id) == ["b1:value"])
        settings.setModuleEnabled(true, AlphaID.id)
        model.reload()
        #expect(model.readings.map(\.entryID) == ["a1:value", "b1:value"])
    }

    @Test func theDropdownFollowsTheReadingsUntilChosen() throws {
        let model = CombinedSettingsModel(features: features, settings: settings)
        model.add(try item("b1"))
        #expect(model.dropdownIDs == [BetaID.id])
        #expect(model.dropdownRows.map(\.featureID) == [BetaID.id, AlphaID.id])
        model.setDropdownIncluded(true, featureID: AlphaID.id)
        #expect(model.dropdownIDs == [BetaID.id, AlphaID.id])
        model.moveDropdownModule(AlphaID.id, to: 0)
        #expect(settings.combinedDropdownModules == [AlphaID.id, BetaID.id])
        model.setDropdownIncluded(false, featureID: BetaID.id)
        #expect(model.dropdownIDs == [AlphaID.id])
    }

    /// The menu bar's order is the features'; Settings lists modules as its sidebar does.
    @Test func modulesAreListedInTheSidebarsOrder() throws {
        let features: [any Feature] = [
            CombinedTestFeature<SoundID>(itemIDs: ["s1"]), CombinedTestFeature<NetworkID>(itemIDs: ["n1"]),
            CombinedTestFeature<DiskID>(itemIDs: ["d1"]),
        ]
        let model = CombinedSettingsModel(features: features, settings: settings)
        #expect(model.addable.map(\.id) == ["disk", "network", "sound"])
        model.setDropdownIncluded(true, featureID: SoundID.id)
        #expect(model.dropdownRows.map(\.featureID) == [SoundID.id, DiskID.id, NetworkID.id])
    }

    /// A module that is switched off has no place, and dragging it back and forth chooses nothing.
    @Test func movingWithoutAChangeSavesNoList() throws {
        let model = CombinedSettingsModel(features: features, settings: settings)
        model.add(try item("b1"))
        #expect(model.dropdownRows.map(\.featureID) == [BetaID.id, AlphaID.id])
        model.moveDropdownModule(AlphaID.id, to: 0)
        model.moveDropdownModule(BetaID.id, to: 0)
        #expect(settings.combinedDropdownModules == nil)
        // Past the modules that are on is the end of those.
        model.setDropdownIncluded(true, featureID: AlphaID.id)
        model.moveDropdownModule(BetaID.id, to: 5)
        #expect(settings.combinedDropdownModules == [AlphaID.id, BetaID.id])
    }

    /// As its readings do. What is changed while it is off is about the modules that have a row.
    @Test func aModuleThatIsOffKeepsItsPlaceInTheDropdown() {
        let features: [any Feature] = [
            CombinedTestFeature<AlphaID>(itemIDs: ["a1"]), CombinedTestFeature<BetaID>(itemIDs: ["b1"]),
            CombinedTestFeature<SoundID>(itemIDs: ["s1"]), CombinedTestFeature<DiskID>(itemIDs: ["d1"]),
        ]
        settings.combinedDropdownModules = [AlphaID.id, BetaID.id, SoundID.id]
        settings.setModuleEnabled(false, BetaID.id)
        let model = CombinedSettingsModel(features: features, settings: settings)
        #expect(model.dropdownRows.map(\.featureID) == [AlphaID.id, SoundID.id, DiskID.id])
        model.moveDropdownModule(SoundID.id, to: 0)
        #expect(model.dropdownIDs == [SoundID.id, AlphaID.id])
        model.setDropdownIncluded(true, featureID: DiskID.id)
        model.setDropdownIncluded(false, featureID: AlphaID.id)
        settings.setModuleEnabled(true, BetaID.id)
        model.reload()
        #expect(model.dropdownIDs == [SoundID.id, BetaID.id, DiskID.id])
    }

    /// Regression: turning Combined on with no readings left it on but out of the menu bar.
    @Test func turningOnWithNoReadingsStartsWithOnePerModuleAndShowsTheItem() {
        let model = CombinedSettingsModel(features: features, settings: settings)
        let controller = controller()
        model.onChange = { controller.reload() }
        #expect(model.readings.isEmpty)
        model.setEnabled(true)
        #expect(model.readings.map(\.entryID) == ["a1:value", "b1:value"])
        #expect(!model.isOnWithoutReadings)
        #expect(controller.combined != nil)
        // Off and on again keeps the user's own readings.
        model.remove(model.readings[0])
        model.setEnabled(false)
        model.setEnabled(true)
        #expect(model.readings.map(\.entryID) == ["b1:value"])
        // Removing every reading leaves it on but drawing nothing, which the page says.
        model.remove(model.readings[0])
        #expect(model.isOnWithoutReadings)
        #expect(controller.combined == nil)
    }

    /// Settings saved on with no readings, before the fix, get the starter readings at launch.
    @Test func settingsSavedOnWithNoReadingsGetStarterReadingsAtLaunch() {
        settings.isCombinedEnabled = true
        let model = CombinedSettingsModel(features: features, settings: settings)
        #expect(model.readings.map(\.entryID) == ["a1:value", "b1:value"])
        settings.isCombinedEnabled = false
        settings.combinedEntries = []
        #expect(CombinedSettingsModel(features: features, settings: settings).readings.isEmpty)
    }
}
