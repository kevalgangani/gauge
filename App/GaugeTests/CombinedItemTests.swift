import AppKit
import Foundation
import GaugeCore
import GaugeUI
import HotkeyKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins the Combined item: the features it keeps running, its status item, its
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

    /// As an alert or a shortcut can ask right after launch.
    @Test func itsDropdownOpensAsSoonAsItHasAPlace() async {
        settings.combinedEntries = [CombinedEntry(templateID: "a1", style: .graph)]
        settings.isCombinedEnabled = true
        let controller = controller()
        controller.reload()
        #expect(!controller.areItemsPlaced)
        #expect(controller.toggleCombinedDropdown())
        #expect(await settles { controller.isCombinedDropdownShown })
        #expect(await settles { alpha.openCount == 1 })
        controller.closeAllDropdowns(nil)
        #expect(await settles { !controller.isCombinedDropdownShown })
    }

    // MARK: - Settings

    /// ⌘, in its dropdown and "Gauge Settings" in its menu, not the page Settings showed last.
    @Test func itsWaysToSettingsOpenItsOwnPage() throws {
        settings.combinedEntries = [CombinedEntry(templateID: "a1", style: .graph)]
        settings.isCombinedEnabled = true
        let controller = controller()
        controller.reload()
        var pages: [SettingsDestination.Page] = []
        controller.itemActions.openSettingsPage = { pages.append($0) }
        try #require(controller.combined).popoverContent.content.rootView.openSettings()
        #expect(pages == [.combined])
        controller.menuActions(instanceID: MenuBarInstanceID.combinedID).openSettings()
        #expect(pages == [.combined, .combined])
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

    /// A module opened before macOS reports the dropdown, half a second after the click.
    @Test func aLateReportDoesNotOpenTheModulesThatWereReplaced() {
        let lifecycle = CombinedDropdownLifecycle()
        lifecycle.focus(on: beta, isPaused: false)
        lifecycle.open([alpha, beta], isPaused: false)
        #expect(alpha.openCount == 0 && beta.openCount == 1)
        lifecycle.close()
        #expect(alpha.closeCount == 0 && beta.closeCount == 1)
        // The next time it opens on all of them again.
        lifecycle.open([alpha, beta], isPaused: false)
        #expect(alpha.openCount == 1 && beta.openCount == 2)
        lifecycle.close()
    }

    @Test func theDropdownOpensAndClosesEveryModuleItShows() async throws {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "b1", style: .value)]
        settings.combinedDropdownModules = [BetaID.id, AlphaID.id]
        let controller = controller()
        controller.reload()
        await controller.waitForItems()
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
        await controller.waitForItems()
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
        await controller.waitForItems()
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
        await controller.waitForItems()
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
}
