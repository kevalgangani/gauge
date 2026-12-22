import AppKit
import Foundation
import GaugeCore
import GaugeUI
import HotkeyKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins the Combined item: its settings, the features it keeps running, its status item, its
/// dropdown's open and close calls on every module it shows, and its hotkey.
///
/// Serialized because every test shares one stable defaults suite, cleared in `init` and `deinit`.
@MainActor
@Suite(.serialized)
final class CombinedItemTests {
    private let defaults: UserDefaults
    private let settings: SettingsStore
    private let alpha = CombinedTestFeature<AlphaID>(itemIDs: ["a1", "a2"])
    private let beta = CombinedTestFeature<BetaID>(itemIDs: ["b1"])

    init() {
        defaults = UserDefaults(suiteName: Self.suiteName) ?? .standard
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.CombinedItemTests"

    private var features: [any Feature] { [alpha, beta] }

    private func controller() -> StatusBarController {
        StatusBarController(
            features: features, settings: settings, sampler: Sampler(), activator: CombinedQuietActivator())
    }

    // MARK: - Settings

    @Test func addsRemovesAndReordersReadings() {
        let model = CombinedSettingsModel(features: features, settings: settings)
        var changes = 0
        model.onChange = { changes += 1 }
        #expect(!model.isEnabled && model.includedIDs.isEmpty)
        #expect(model.rows.map(\.id).prefix(2) == ["a1:value", "a1:graph"])
        model.setIncluded(true, entry: CombinedEntry(templateID: "b1", style: .graph))
        model.setIncluded(true, entry: CombinedEntry(templateID: "a2", style: .value))
        #expect(model.includedIDs == ["b1:graph", "a2:value"])
        // Chosen readings lead the list, in order.
        #expect(model.rows.map(\.id).prefix(2) == ["b1:graph", "a2:value"])
        model.moveEntry("a2:value", by: -1)
        #expect(model.includedIDs == ["a2:value", "b1:graph"])
        model.moveRows(fromOffsets: [0], toOffset: 2)
        #expect(model.includedIDs == ["b1:graph", "a2:value"])
        model.setAppearance(MenuBarAppearance(graphWidth: .wide), entryID: "b1:graph")
        #expect(model.options(entryID: "b1:graph")?.appearance.graphWidth == .wide)
        model.setIncluded(false, entry: CombinedEntry(templateID: "b1", style: .graph))
        #expect(model.includedIDs == ["a2:value"])
        #expect(settings.combinedAppearance(entryID: "b1:graph") == .standard)
        model.setEnabled(true)
        #expect(changes == 7)
        let reread = CombinedSettingsModel(features: features, settings: SettingsStore(defaults: defaults))
        #expect(reread.isEnabled && reread.includedIDs == ["a2:value"])
    }

    @Test func aModuleThatIsOffIsLeftOutButKeepsItsReadings() {
        let model = CombinedSettingsModel(features: features, settings: settings)
        model.setIncluded(true, entry: CombinedEntry(templateID: "a1", style: .value))
        model.setIncluded(true, entry: CombinedEntry(templateID: "b1", style: .value))
        settings.setModuleEnabled(false, AlphaID.id)
        model.reload()
        #expect(model.includedIDs == ["b1:value"])
        #expect(!model.rows.contains { $0.feature === alpha })
        #expect(model.dropdownIDs == [BetaID.id])
        #expect(model.labelEntries.map(\.id) == ["b1:value"])
        settings.setModuleEnabled(true, AlphaID.id)
        model.reload()
        #expect(model.includedIDs == ["a1:value", "b1:value"])
    }

    @Test func theDropdownFollowsTheReadingsUntilChosen() {
        let model = CombinedSettingsModel(features: features, settings: settings)
        model.setIncluded(true, entry: CombinedEntry(templateID: "b1", style: .value))
        #expect(model.dropdownIDs == [BetaID.id])
        #expect(model.dropdownRows.map(\.featureID) == [BetaID.id, AlphaID.id])
        model.setDropdownIncluded(true, featureID: AlphaID.id)
        #expect(model.dropdownIDs == [BetaID.id, AlphaID.id])
        model.moveDropdownModule(AlphaID.id, by: -1)
        #expect(settings.combinedDropdownModules == [AlphaID.id, BetaID.id])
        model.setDropdownIncluded(false, featureID: BetaID.id)
        #expect(model.dropdownIDs == [AlphaID.id])
    }

    /// Regression: turning Combined on with no readings left it on but out of the menu bar.
    @Test func turningOnWithNoReadingsStartsWithOnePerModuleAndShowsTheItem() {
        let model = CombinedSettingsModel(features: features, settings: settings)
        let controller = controller()
        model.onChange = { controller.reload() }
        #expect(model.includedIDs.isEmpty)
        model.setEnabled(true)
        #expect(model.includedIDs == ["a1:value", "b1:value"])
        #expect(!model.isOnWithoutReadings)
        #expect(controller.combined != nil)
        // Off and on again keeps the user's own readings.
        model.setIncluded(false, entry: CombinedEntry(templateID: "a1", style: .value))
        model.setEnabled(false)
        model.setEnabled(true)
        #expect(model.includedIDs == ["b1:value"])
        // Unticking every reading leaves it on but drawing nothing, which the page says.
        model.setIncluded(false, entry: CombinedEntry(templateID: "b1", style: .value))
        #expect(model.isOnWithoutReadings)
        #expect(controller.combined == nil)
    }

    /// Settings saved on with no readings, before the fix, get the starter readings at launch.
    @Test func settingsSavedOnWithNoReadingsGetStarterReadingsAtLaunch() {
        settings.isCombinedEnabled = true
        let model = CombinedSettingsModel(features: features, settings: settings)
        #expect(model.includedIDs == ["a1:value", "b1:value"])
        settings.isCombinedEnabled = false
        settings.combinedEntries = []
        #expect(CombinedSettingsModel(features: features, settings: settings).includedIDs.isEmpty)
    }

    // MARK: - Menu bar

    /// Off by default; on, one status item, and the features it shows run without items of their own.
    @Test func showsOneItemAndRunsItsFeatures() {
        settings.setEnabled(false, itemID: "a1")
        settings.setEnabled(false, itemID: "a2")
        settings.combinedEntries = [CombinedEntry(templateID: "a1", style: .graph)]
        let controller = controller()
        controller.reload()
        #expect(controller.combined == nil)
        #expect(alpha.startCount == 0)
        settings.isCombinedEnabled = true
        settings.menuBarOrder = ["combined", "b1"]
        controller.reload()
        #expect(controller.combined != nil)
        #expect(controller.displayedItemIDs == ["combined", "b1"])
        #expect(alpha.startCount == 1)
        #expect(controller.combined?.statusItem.button?.accessibilityLabel() == "Combined")
        // Turning the module off takes its readings out, and stops it.
        settings.setModuleEnabled(false, AlphaID.id)
        controller.reload()
        #expect(controller.combined == nil)
        #expect(alpha.stopCount == 1)
    }

    /// A restyle that changes nothing keeps the label; a changed reading list rebuilds it.
    @Test func rebuildsTheLabelOnlyWhenItsReadingsChange() throws {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "a1", style: .graph)]
        let controller = controller()
        controller.reload()
        let combined = try #require(controller.combined)
        controller.restyleCombined()
        controller.reload()
        #expect(combined.labelRebuilds == 0)
        #expect(combined.signature.map(\.id) == ["a1:graph"])
        settings.combinedEntries = [
            CombinedEntry(templateID: "a1", style: .graph), CombinedEntry(templateID: "b1", style: .value),
        ]
        controller.reload()
        #expect(controller.combined === combined)
        #expect(combined.signature.map(\.id) == ["a1:graph", "b1:value"])
        #expect(combined.labelRebuilds == 1)
    }

    // MARK: - Dropdown

    @Test func lifecycleTellsEveryShownFeatureAndRespectsPause() {
        let lifecycle = CombinedDropdownLifecycle()
        lifecycle.open([alpha, beta], isPaused: false)
        #expect(alpha.openCount == 1 && beta.openCount == 1)
        lifecycle.focus(on: beta, isPaused: false)
        #expect(alpha.closeCount == 1 && beta.closeCount == 0)
        lifecycle.close()
        #expect(beta.closeCount == 1)
        lifecycle.open([alpha, beta], isPaused: true)
        #expect(alpha.openCount == 1 && beta.openCount == 1)
        lifecycle.close()
        #expect(alpha.closeCount == 1 && beta.closeCount == 1)
    }

    @Test func theDropdownOpensAndClosesEveryModuleItShows() async throws {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "b1", style: .value)]
        settings.combinedDropdownModules = [BetaID.id, AlphaID.id]
        let controller = controller()
        controller.reload()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(controller.toggleCombinedDropdown())
        #expect(await settles { controller.isCombinedDropdownShown })
        #expect(await settles { self.alpha.openCount == 1 && self.beta.openCount == 1 })
        // A module's dropdown closes the Combined one.
        controller.toggleDropdown(itemID: "b1")
        #expect(await settles { !controller.isCombinedDropdownShown && controller.shownDropdownIDs == ["b1"] })
        #expect(alpha.closeCount == 1)
        controller.toggleDropdown(itemID: "b1")
        #expect(await settles { controller.shownDropdownIDs.isEmpty })
    }

    /// The menu bar can be rebuilt after a dropdown has left the screen but before macOS says
    /// it closed; its features must still be told.
    @Test func rebuildingWhileTheDropdownClosesStillTellsItsModules() async throws {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "b1", style: .value)]
        settings.combinedDropdownModules = [BetaID.id, AlphaID.id]
        let controller = controller()
        controller.reload()
        try? await Task.sleep(for: .milliseconds(300))
        controller.toggleCombinedDropdown()
        #expect(await settles { self.alpha.openCount == 1 && self.beta.openCount == 1 })
        let combined = try #require(controller.combined)
        combined.popover.delegate = nil
        combined.popover.close()
        #expect(await settles { !controller.isCombinedDropdownShown })
        #expect(alpha.closeCount == 0)
        controller.removeCombined()
        #expect(alpha.closeCount == 1 && beta.closeCount == 1)
    }

    @Test func rebuildingWhileAModulesDropdownClosesStillTellsIt() async throws {
        let controller = controller()
        controller.reload()
        try? await Task.sleep(for: .milliseconds(300))
        controller.toggleDropdown(itemID: "b1")
        #expect(await settles { self.beta.openCount == 1 })
        let popover = try #require(controller.entries["b1"]?.popover)
        popover.delegate = nil
        popover.close()
        #expect(await settles { controller.shownDropdownIDs.isEmpty })
        #expect(beta.closeCount == 0)
        settings.setModuleEnabled(false, AlphaID.id)
        controller.reload()
        #expect(beta.closeCount == 1)
    }

    @Test func clickingAModuleShowsItsFullDropdownInPlace() async throws {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "a1", style: .value)]
        settings.combinedDropdownModules = [AlphaID.id, BetaID.id]
        let controller = controller()
        controller.reload()
        try? await Task.sleep(for: .milliseconds(300))
        controller.toggleCombinedDropdown()
        #expect(await settles { self.beta.openCount == 1 })
        controller.showModuleInCombined(alpha)
        #expect(controller.isCombinedDropdownShown)
        #expect(beta.closeCount == 1 && alpha.closeCount == 0)
        controller.toggleCombinedDropdown()
        #expect(await settles { self.alpha.closeCount == 1 })
    }

    @Test func theHotkeyDoesNothingWithoutTheItem() {
        let controller = controller()
        controller.reload()
        #expect(!controller.toggleCombinedDropdown())
    }

    // MARK: - Hotkey

    @Test func combinedHasItsOwnHotkeyAndNoDuplicates() {
        let store = MemoryHotkeyStore()
        let hotkeys = DropdownHotkeys(featureIDs: [AlphaID.id], store: store)
        #expect(DropdownHotkeys.combinedName == "dropdown.combined")
        #expect(hotkeys.names == ["dropdown.alpha", "dropdown.combined"])
        let key = Hotkey(carbonKeyCode: 40, carbonModifiers: 2048)
        store.setHotkey(key, named: "dropdown.alpha")
        let combined = hotkeys.combinedEditModel()
        combined.record(key)
        #expect(combined.conflictingName == "dropdown.alpha")
        #expect(!combined.canSave)
        combined.record(Hotkey(carbonKeyCode: 41, carbonModifiers: 2048))
        combined.save()
        #expect(hotkeys.combinedHotkey == Hotkey(carbonKeyCode: 41, carbonModifiers: 2048))
        let module = hotkeys.editModel(for: AlphaID.id)
        module.record(Hotkey(carbonKeyCode: 41, carbonModifiers: 2048))
        #expect(module.conflictingName == "dropdown.combined")
    }

    /// Regression: General → Hotkeys kept the edited dropdown's name in its own state, which
    /// the sheet read as nil, so Edit… opened an empty sheet that couldn't be closed. The
    /// name now travels with the draft, in the sheet's item.
    @Test func theHotkeysSheetItemCarriesItsNameAndDraft() {
        let hotkeys = DropdownHotkeys(featureIDs: [AlphaID.id], store: MemoryHotkeyStore())
        let draft = hotkeys.combinedEditModel()
        let edit = HotkeysSettingsSection.Edit(name: HotkeysSettingsSection.combinedName, model: draft)
        #expect(String(localized: edit.name) == "Combined")
        #expect(edit.model === draft && edit.id == draft.id)
    }

    /// Waits up to two seconds, letting the run loop turn, for `condition` to hold.
    private func settles(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }
}

// MARK: - Fakes

private protocol CombinedTestID {
    static var id: FeatureID { get }
}

private enum AlphaID: CombinedTestID {
    static let id: FeatureID = "alpha"
}

private enum BetaID: CombinedTestID {
    static let id: FeatureID = "beta"
}

/// A module counting its lifecycle calls; its items are off by default except the first.
@MainActor
private final class CombinedTestFeature<ID: CombinedTestID>: Feature {
    static var id: FeatureID { ID.id }
    static var displayName: LocalizedStringResource { LocalizedStringResource(stringLiteral: ID.id.rawValue) }
    static var symbolName: String { "circle" }

    let itemIDs: [String]
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var openCount = 0
    private(set) var closeCount = 0

    init(itemIDs: [String]) {
        self.itemIDs = itemIDs
    }

    let isAvailable = true
    var menuBarItems: [MenuBarItem] {
        itemIDs.map { id in
            MenuBarItem(
                id: id, title: "Item", caption: "Item", symbolName: "circle", tint: .gray, defaultEnabled: true,
                supportedStyles: [.value, .graph],
                reading: { MenuBarReading(valueText: "1", fraction: 0.1, warningValue: nil) })
        }
    }
    var detailView: AnyView { AnyView(Color.clear.frame(width: 100, height: 40)) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) { startCount += 1 }
    func stop() { stopCount += 1 }
    func detailDidOpen() { openCount += 1 }
    func detailDidClose() { closeCount += 1 }
}

/// Keeps hotkeys in memory.
@MainActor
private final class MemoryHotkeyStore: HotkeyStoring {
    private var hotkeys: [String: Hotkey] = [:]
    func hotkey(named name: String) -> Hotkey? { hotkeys[name] }
    func setHotkey(_ hotkey: Hotkey?, named name: String) { hotkeys[name] = hotkey }
}

/// Opens dropdowns without activating the test host or moving focus.
@MainActor
private final class CombinedQuietActivator: DropdownActivating {
    func activateApp() {}
    func makeKey(_ window: NSWindow?) {}
    func returnFocus() {}
}
