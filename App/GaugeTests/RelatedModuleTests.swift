import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins how a dropdown shows and opens related modules: they run while it is open, their line has
/// their value, and opening one swaps the content of the same dropdown.
@MainActor
@Suite(.showsNothing, .serialized)
final class RelatedModuleTests {
    private let defaults = TestDefaults().defaults
    private let settings: SettingsStore

    init() {
        settings = SettingsStore(defaults: defaults)
    }

    private let main = MainFeature(itemIDs: ["main"])

    private func controller(_ side: SideFeature) async -> StatusBarController {
        let controller = StatusBarController(
            features: [main, side], settings: settings, sampler: Sampler(), activator: QuietActivator())
        controller.reload()
        await controller.waitForItems()
        return controller
    }

    private func close(_ controller: StatusBarController) async {
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !controller.isAnyDropdownOpen })
    }

    // MARK: Running

    @Test func aRelatedModuleRunsWhileTheDropdownIsOpen() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        #expect(!side.isRunning)
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.isDetailOpen })
        #expect(side.isRunning)
        // Only its line is on screen, not its dropdown.
        #expect(side.openCount == 0)
        await close(controller)
        #expect(await waitUntil { !side.isRunning })
        #expect(side.startCount == 1 && side.stopCount == 1)
    }

    @Test func itKeepsRunningForItsOwnItem() async {
        let side = SideFeature(itemIDs: ["side"])
        let controller = await controller(side)
        #expect(side.isRunning)
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.isDetailOpen })
        await close(controller)
        #expect(await waitUntil { !main.isDetailOpen })
        #expect(side.startCount == 1 && side.stopCount == 0)
    }

    @Test func oneThatIsOffOrUnavailableNeverRuns() async {
        for isAvailable in [true, false] {
            let side = SideFeature(itemIDs: ["side"], isAvailable: isAvailable, isShownByDefault: false)
            settings.setModuleEnabled(!isAvailable, SideFeature.id)
            let controller = await controller(side)
            controller.toggleDropdown(itemID: "main")
            #expect(await waitUntil { main.isDetailOpen })
            #expect(side.startCount == 0)
            await close(controller)
            #expect(await waitUntil { !main.isDetailOpen })
        }
    }

    /// It isn't in the menu bar, so its history would have holes wherever the dropdown was closed.
    @Test func oneThatOnlyRunsForItsLineIsNotRecorded() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.isDetailOpen })
        #expect(controller.featuresRunningUnseen == [SideFeature.id])
        await close(controller)
        #expect(await waitUntil { controller.featuresRunningUnseen.isEmpty })
    }

    // MARK: Switched off meanwhile

    /// The module itself, or the one its dropdown has a line of.
    @Test(arguments: ["main", "side"] as [FeatureID])
    func aDropdownClosesWhenAModuleItShowsIsSwitchedOff(id: FeatureID) async {
        let controller = await controller(SideFeature(itemIDs: ["side"], isShownByDefault: false))
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.isDetailOpen })
        // Something else changing leaves it open.
        controller.reload()
        #expect(controller.shownDropdownIDs == ["main"])
        settings.setModuleEnabled(false, id)
        controller.reload()
        #expect(await waitUntil { !controller.isAnyDropdownOpen })
        #expect(await waitUntil { controller.entries["main"] == nil || id == SideFeature.id })
    }

    @Test func soDoesCombinedWithItsBlock() async {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        settings.combinedDropdownModules = [MainFeature.id, SideFeature.id]
        let controller = await controller(SideFeature(itemIDs: ["side"], isShownByDefault: false))
        controller.toggleCombinedDropdown()
        #expect(await waitUntil { controller.combined?.lifecycle.summarized.count == 2 })
        settings.setModuleEnabled(false, SideFeature.id)
        controller.reload()
        #expect(await waitUntil { !controller.isCombinedDropdownShown })
    }

    // MARK: Holding a module running

    /// As Settings does while it previews a dropdown.
    @Test func aModuleRunsAsLongAsSomethingHoldsIt() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        var first: ModuleHold? = controller.holdRunning([SideFeature.id])
        var second: ModuleHold? = controller.holdRunning([SideFeature.id])
        #expect(side.isRunning)
        first = nil
        #expect(side.isRunning)
        // Showing the menu bar again doesn't end it.
        controller.reload()
        #expect(side.startCount == 1 && side.stopCount == 0)
        second = nil
        #expect(!side.isRunning)
        #expect(first == nil && second == nil)
    }

    @Test func holdingStartsNothingThatIsOffUnavailableOrPaused() async {
        let unavailable = SideFeature(itemIDs: ["side"], isAvailable: false)
        let hold = await controller(unavailable).holdRunning([SideFeature.id])
        #expect(unavailable.startCount == 0)
        withExtendedLifetime(hold) {}

        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        settings.setModuleEnabled(false, SideFeature.id)
        withExtendedLifetime(controller.holdRunning([SideFeature.id])) { #expect(side.startCount == 0) }
        settings.setModuleEnabled(true, SideFeature.id)
        controller.pause.toggle()
        let paused = controller.holdRunning([SideFeature.id])
        #expect(side.startCount == 0)
        // Held through the pause, it starts when monitoring resumes.
        withExtendedLifetime(paused) { controller.pause.toggle() }
        #expect(side.startCount == 1)
    }

    // MARK: The line

    @Test func theLineHasTheModulesNameSymbolAndValue() async {
        let side = SideFeature(itemIDs: ["side"])
        let summary = await controller(side).relatedSummary(of: SideFeature.id)
        #expect(summary == RelatedSummary(title: "Side", symbolName: "gauge.gpu", value: "17%"))
    }

    @Test func thereIsNoLineWithoutAValueOrTheModule() async {
        let side = SideFeature(itemIDs: ["side"], value: nil)
        let controller = await controller(side)
        #expect(controller.relatedSummary(of: SideFeature.id) == nil)
        side.relatedValue = "17%"
        #expect(controller.relatedSummary(of: SideFeature.id) != nil)
        settings.setModuleEnabled(false, SideFeature.id)
        #expect(controller.relatedSummary(of: SideFeature.id) == nil)
        #expect(controller.relatedSummary(of: "missing") == nil)
        let unavailable = SideFeature(itemIDs: ["side"], isAvailable: false)
        settings.setModuleEnabled(true, SideFeature.id)
        #expect(await self.controller(unavailable).relatedSummary(of: SideFeature.id) == nil)
    }

    // MARK: Opening it in place

    @Test func openingItSwapsTheDropdownsContent() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.isDetailOpen })
        controller.showModule(SideFeature.id, inDropdownOf: "main")
        #expect(controller.shownDropdownIDs == ["main"])
        #expect(main.closeCount == 1)
        #expect(side.openCount == 1 && side.isRunning)
        await close(controller)
        #expect(await waitUntil { side.closeCount == 1 })
        // Told once, though its content was swapped out before the dropdown closed.
        #expect(main.openCount == 1 && main.closeCount == 1)
        #expect(await waitUntil { !side.isRunning })
    }

    @Test func theNextClickShowsTheItemsOwnModule() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.isDetailOpen })
        controller.showModule(SideFeature.id, inDropdownOf: "main")
        await close(controller)
        #expect(await waitUntil { !side.isDetailOpen })
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.openCount == 2 })
        #expect(side.openCount == 1)
        await close(controller)
        #expect(await waitUntil { main.closeCount == 2 })
    }

    @Test func aClosedDropdownOrAMissingModuleChangesNothing() async {
        let side = SideFeature(itemIDs: ["side"])
        let controller = await controller(side)
        controller.showModule(SideFeature.id, inDropdownOf: "main")
        #expect(side.openCount == 0)
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.isDetailOpen })
        controller.showModule("missing", inDropdownOf: "main")
        #expect(main.closeCount == 0)
        await close(controller)
        #expect(await waitUntil { !main.isDetailOpen })
    }

    // MARK: Opening and closing

    /// macOS reporting the same popover twice must not leave a module sampling for ever.
    @Test func aRepeatedReportOfTheSameDropdownCountsOnce() async throws {
        let controller = await controller(SideFeature(itemIDs: ["side"]))
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.isDetailOpen })
        let popover = try #require(controller.entries["main"]?.popover)
        controller.popoverDidShow(Notification(name: NSPopover.didShowNotification, object: popover))
        #expect(main.openCount == 1)
        await close(controller)
        #expect(await waitUntil { main.closeCount == 1 })
    }

    // MARK: Opened rows

    /// An open process could have quit hours before the dropdown opens again.
    @Test func openedRowsCloseWithTheDropdown() async throws {
        let controller = await controller(SideFeature(itemIDs: ["side"]))
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.isDetailOpen })
        let rows = try #require(controller.entries["main"]?.popoverContent.content.rootView.openRow)
        rows.toggle("process")
        await close(controller)
        #expect(await waitUntil { rows.openID == nil })
    }

    @Test func openedRowsCloseWithTheCombinedDropdown() async throws {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        let controller = await controller(SideFeature(itemIDs: ["side"]))
        #expect(controller.toggleCombinedDropdown())
        #expect(await waitUntil { controller.isCombinedDropdownShown })
        let rows = try #require(controller.combined?.popoverContent.content.rootView.openRow)
        rows.toggle("process")
        await close(controller)
        #expect(await waitUntil { rows.openID == nil })
    }

    /// From Combined, a module's full dropdown has its related line too.
    @Test func aModuleOpenedFromCombinedRunsItsRelatedOnes() async {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        controller.toggleCombinedDropdown()
        #expect(await waitUntil { controller.isCombinedDropdownShown && main.isDetailOpen })
        #expect(!side.isRunning)
        controller.showModuleInCombined(main)
        #expect(side.isRunning)
        await close(controller)
        #expect(await waitUntil { !side.isRunning })
    }
}
