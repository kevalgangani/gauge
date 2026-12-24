import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins where a module with nothing in the menu bar opens: at the item of a module that has a line
/// of it, for a clicked alert and for its shortcut alike. In 1.7.0 an alert about the GPU opened
/// CPU's dropdown and one about a Bluetooth device Battery's, which they were part of.
@MainActor
@Suite(.serialized)
final class RelatedAlertTests {
    private let defaults = TestDefaults().defaults
    private let settings: SettingsStore
    private let main = MainFeature(itemIDs: ["main"])
    private let alert = AlertTarget(featureID: SideFeature.id, itemID: "side")

    init() {
        settings = SettingsStore(defaults: defaults)
    }

    private func controller(_ side: SideFeature) async -> StatusBarController {
        let controller = StatusBarController(
            features: [main, side], settings: settings, sampler: Sampler(), activator: QuietDropdownActivator())
        controller.reload()
        await controller.waitForItems()
        return controller
    }

    private func close(_ controller: StatusBarController) async {
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !controller.isAnyDropdownOpen })
    }

    @Test func anAlertOpensTheModuleAtTheItemThatHasALineOfIt() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        #expect(controller.openDropdown(for: alert))
        #expect(await waitUntil { side.isDetailOpen })
        #expect(controller.shownDropdownIDs == ["main"])
        // It opens on the module at once, not on the item's own first.
        #expect(main.openCount == 0)
        // Clicking another alert about it leaves it open.
        #expect(controller.openDropdown(for: alert))
        #expect(controller.shownDropdownIDs == ["main"])
        #expect(side.openCount == 1)
        await close(controller)
        #expect(await waitUntil { side.closeCount == 1 })
        // The next click shows the item's own module again.
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.isDetailOpen })
        #expect(side.openCount == 1)
        await close(controller)
        #expect(await waitUntil { !main.isDetailOpen })
    }

    @Test func anAlertChangesTheDropdownThatIsAlreadyOpen() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.isDetailOpen })
        #expect(controller.openDropdown(for: alert))
        #expect(controller.shownDropdownIDs == ["main"])
        #expect(side.openCount == 1 && main.closeCount == 1)
        // And back, for one about the item's own module.
        #expect(controller.openDropdown(for: AlertTarget(featureID: MainFeature.id, itemID: "main")))
        #expect(main.openCount == 2 && side.closeCount == 1)
        await close(controller)
        #expect(await waitUntil { main.closeCount == 2 })
    }

    /// Between the click and the item's place in the menu bar the module can be switched off.
    @Test func aModuleSwitchedOffMeanwhileLeadsToItsSettings() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = StatusBarController(
            features: [main, side], settings: settings, sampler: Sampler(), activator: QuietDropdownActivator())
        var pages: [SettingsDestination.Page] = []
        controller.itemActions.openSettingsPage = { pages.append($0) }
        controller.reload()
        #expect(controller.openDropdown(for: alert))
        settings.setModuleEnabled(false, SideFeature.id)
        controller.reload()
        #expect(await waitUntil { pages == [.module(SideFeature.id)] })
        #expect(controller.shownDropdownIDs.isEmpty && side.openCount == 0 && main.openCount == 0)
    }

    @Test func itsOwnItemComesFirst() async {
        let side = SideFeature(itemIDs: ["side"])
        let controller = await controller(side)
        #expect(controller.openDropdown(for: alert))
        #expect(await waitUntil { side.isDetailOpen })
        #expect(controller.shownDropdownIDs == ["side"])
        await close(controller)
        #expect(await waitUntil { !side.isDetailOpen })
    }

    /// Combined shows the module among its own; at another module's item it stands in for that one.
    @Test func theCombinedDropdownComesBeforeAnotherModulesItem() async {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "side", style: .value)]
        settings.combinedDropdownModules = [SideFeature.id, MainFeature.id]
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        #expect(controller.openDropdown(for: alert))
        #expect(await waitUntil { side.isDetailOpen })
        #expect(controller.isCombinedDropdownShown && controller.shownDropdownIDs.isEmpty)
        // Open on another module's full dropdown, it changes to this one's.
        controller.showModuleInCombined(main)
        #expect(main.isDetailOpen && !side.isDetailOpen)
        #expect(controller.openDropdown(for: alert))
        #expect(side.isDetailOpen && !main.isDetailOpen)
        await close(controller)
        #expect(await waitUntil { !side.isDetailOpen })
        // Without the module in Combined, the item with a line of it is next.
        settings.combinedDropdownModules = [MainFeature.id]
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        controller.reload()
        await controller.waitForItems()
        #expect(controller.openDropdown(for: alert))
        #expect(await waitUntil { controller.shownDropdownIDs == ["main"] && side.isDetailOpen })
        #expect(!controller.isCombinedDropdownShown)
        await close(controller)
    }

    /// A shortcut may open a related module instead, as before the modules were split. An alert is
    /// about this one, so Settings opens.
    @Test func anAlertNeverOpensAnotherModule() async {
        settings.setEnabled(false, itemID: "main")
        let side = SideFeature(itemIDs: ["side"])
        let controller = await controller(side)
        #expect(controller.hotkeyTarget(for: MainFeature.id) == .related(item: "side", SideFeature.id))
        #expect(!controller.openDropdown(for: AlertTarget(featureID: MainFeature.id, itemID: "main")))
        #expect(!controller.isAnyDropdownOpen)
    }

    // MARK: While a dropdown closes

    /// Clicking a notification closes the dropdown that is open, which takes half a second.
    @Test func anAlertOpensTheDropdownThatIsClosing() async {
        let side = SideFeature(itemIDs: ["side"])
        let controller = await controller(side)
        #expect(controller.openDropdown(for: alert))
        #expect(await waitUntil { side.openCount == 1 })
        controller.closeAllDropdowns(nil)
        #expect(controller.openDropdown(for: alert))
        #expect(await waitUntil { side.closeCount == 1 && side.openCount == 2 })
        #expect(controller.shownDropdownIDs == ["side"])
        await close(controller)
    }

    @Test func anAlertOpensTheCombinedDropdownThatIsClosing() async {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "side", style: .value)]
        settings.combinedDropdownModules = [SideFeature.id]
        settings.setEnabled(false, itemID: "main")
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        controller.toggleCombinedDropdown()
        #expect(await waitUntil { side.openCount == 1 })
        controller.closeAllDropdowns(nil)
        #expect(controller.openDropdown(for: alert))
        #expect(await waitUntil { side.closeCount == 1 && side.openCount == 2 })
        #expect(controller.isCombinedDropdownShown)
        await close(controller)
    }

    /// The click on an item that closes its dropdown must not open it again.
    @Test func aClickOnTheItemOfAClosingDropdownLeavesItClosed() async throws {
        let controller = await controller(SideFeature(itemIDs: ["side"]))
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.openCount == 1 })
        let popover = try #require(controller.entries["main"]?.popover)
        controller.closeAllDropdowns(nil)
        #expect(popover.isShown)
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.closeCount == 1 && !popover.isShown })
        #expect(controller.waitingDropdown == nil)
        #expect(main.openCount == 1)
    }

    /// A dropdown can be asked for on another module and never appear. The next click is about the item.
    @Test func aDropdownThatNeverShowedLeavesItsModuleBehind() async {
        let side = SideFeature(itemIDs: ["side"])
        let controller = await controller(side)
        controller.setModule(side, inDropdownOf: "main")
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.openCount == 1 })
        #expect(side.openCount == 0)
        #expect(controller.moduleShown(inDropdownOf: "main") === main)
        await close(controller)
    }

    @Test func onlyWhenNothingCanOpenItSettingsDoes() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        let model = SettingsModel(
            features: controller.features, settings: settings, sampler: controller.sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        settings.setModuleEnabled(false, SideFeature.id)
        #expect(!controller.openDropdown(for: alert))
        settings.setModuleEnabled(true, SideFeature.id)
        settings.setEnabled(false, itemID: "main")
        controller.reload()
        model.open(alert)
        #expect(model.destination == .module(SideFeature.id, .alerts))
        #expect(!controller.isAnyDropdownOpen)
    }

    @Test func itsShortcutFollowsTheSameRule() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        #expect(controller.hotkeyTarget(for: SideFeature.id) == .related(item: "main", SideFeature.id))
        #expect(controller.toggleDropdown(featureID: SideFeature.id))
        #expect(await waitUntil { side.isDetailOpen })
        #expect(controller.shownDropdownIDs == ["main"] && main.openCount == 0)
        #expect(controller.toggleDropdown(featureID: SideFeature.id))
        #expect(await waitUntil { side.closeCount == 1 })
        #expect(controller.shownDropdownIDs.isEmpty)
    }

    /// Opened while paused, it still isn't the item's own module that hears of it.
    @Test func whilePausedTheItemsOwnModuleIsNotTold() async throws {
        main.startsWhilePaused = true
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        controller.pause.toggle()
        let report = PopoverReport(try #require(controller.entries["main"]?.popover))
        #expect(controller.openDropdown(for: alert))
        #expect(await waitUntil { report.hasShown })
        await close(controller)
        #expect(main.openCount == 0 && side.openCount == 0)
        controller.pause.toggle()
    }
}
