import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins the Combined dropdown: what it draws, going into a module and back, and what its modules are
/// told, which decides what is read.
@MainActor
@Suite(.serialized)
final class CombinedDropdownTests {
    private let settings = SettingsStore(defaults: TestDefaults().defaults)
    private let alpha = CombinedTestFeature<AlphaID>(itemIDs: ["a1"])
    private let beta = CombinedTestFeature<BetaID>(itemIDs: ["b1"])

    init() {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "a1", style: .value)]
        settings.combinedDropdownModules = [AlphaID.id, BetaID.id]
        alpha.detail = "Graph of alpha"
    }

    // MARK: - What the modules are told

    @Test func everyModuleHearsOfItsSummaryAndOnlyTheOpenBlockOfMore() {
        let lifecycle = CombinedDropdownLifecycle()
        lifecycle.open([alpha, beta], isPaused: false)
        #expect(alpha.isSummaryOpen && beta.isSummaryOpen && !alpha.isDetailOpen && !beta.isDetailOpen)
        lifecycle.openBlock(of: alpha, isPaused: false)
        #expect(alpha.isDetailOpen && alpha.isSummaryOpen)
        lifecycle.openBlock(of: beta, isPaused: false)
        #expect(!alpha.isDetailOpen && beta.isDetailOpen)
        lifecycle.close()
        #expect(!alpha.isSummaryOpen && !beta.isSummaryOpen && !beta.isDetailOpen)
        #expect(alpha.summaryOpenCount == 1 && beta.openCount == 1)
    }

    @Test func goingIntoAModuleAndBackTellsEveryoneOnce() {
        let lifecycle = CombinedDropdownLifecycle()
        lifecycle.open([alpha, beta], isPaused: false)
        lifecycle.openBlock(of: alpha, isPaused: false)
        lifecycle.focus(on: alpha, isPaused: false)
        #expect(alpha.isDetailOpen && !alpha.isSummaryOpen && !beta.isSummaryOpen)
        // Its detail was open already, so nothing starts again.
        #expect(alpha.openCount == 1)
        lifecycle.unfocus(showing: [alpha, beta], openBlock: alpha, isPaused: false)
        #expect(alpha.isDetailOpen && alpha.isSummaryOpen && beta.isSummaryOpen && alpha.openCount == 1)
        lifecycle.focus(on: beta, isPaused: false)
        #expect(!alpha.isDetailOpen && beta.isDetailOpen)
        lifecycle.close()
        #expect(!beta.isDetailOpen && !beta.isSummaryOpen)
    }

    /// While monitoring is paused only the modules that go on hear of it.
    @Test func whilePausedNobodyIsTold() {
        let lifecycle = CombinedDropdownLifecycle()
        lifecycle.open([alpha, beta], isPaused: true)
        lifecycle.openBlock(of: alpha, isPaused: true)
        lifecycle.focus(on: beta, isPaused: true)
        lifecycle.close()
        #expect(alpha.summaryOpenCount == 0 && alpha.openCount == 0 && beta.openCount == 0 && beta.closeCount == 0)
    }

    /// A module opened before macOS reports the dropdown, half a second after the click.
    @Test func aLateReportDoesNotOpenTheModulesThatWereReplaced() {
        let lifecycle = CombinedDropdownLifecycle()
        lifecycle.focus(on: beta, isPaused: false)
        lifecycle.open([alpha, beta], isPaused: false)
        #expect(!alpha.isSummaryOpen && beta.isDetailOpen)
        lifecycle.close()
        // The next time it opens on all of them again.
        lifecycle.open([alpha, beta], isPaused: false)
        #expect(alpha.isSummaryOpen && beta.isSummaryOpen && !beta.isDetailOpen)
        lifecycle.close()
    }

    /// So can a block be, and it stays open.
    @Test func aLateReportKeepsTheBlockThatWasOpened() {
        let lifecycle = CombinedDropdownLifecycle()
        lifecycle.openBlock(of: alpha, isPaused: false)
        lifecycle.open([alpha, beta], isPaused: false)
        #expect(alpha.isDetailOpen && alpha.isSummaryOpen && alpha.openCount == 1)
        lifecycle.close()
        #expect(!alpha.isDetailOpen)
    }

    // MARK: - The dropdown

    private func openDropdown() async -> StatusBarController {
        let controller = StatusBarController(
            features: [alpha, beta], settings: settings, sampler: Sampler(), activator: CombinedQuietActivator())
        controller.reload()
        await controller.waitForItems()
        controller.toggleCombinedDropdown()
        #expect(await waitUntil { self.alpha.isSummaryOpen && self.beta.isSummaryOpen })
        return controller
    }

    /// What VoiceOver reads of the dropdown.
    private func spoken(_ controller: StatusBarController) -> [String] {
        guard let view = controller.combined?.popoverContent.content.view else { return [] }
        view.layoutSubtreeIfNeeded()
        return AccessibilityElement(of: view).all.map(\.spoken).filter { !$0.isEmpty }
    }

    private func press(_ label: String, in controller: StatusBarController) throws {
        let view = try #require(controller.combined?.popoverContent.content.view)
        let element = AccessibilityElement(of: view).all.first { $0.label == label && $0.canBePressed }
        try #require(element, "\(spoken(controller))").press()
    }

    @Test func itHasATitleBarAndABlockForEveryModule() async throws {
        let controller = await openDropdown()
        #expect(await waitUntil { spoken(controller).contains("Summary of beta") })
        let lines = spoken(controller)
        #expect(
            lines == ["Combined", "Gauge Settings", "alpha, Collapsed", "Summary of alpha", "beta", "Summary of beta"])
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !self.alpha.isSummaryOpen })
    }

    /// The name opens the block, the button the module's dropdown, and back leads to the block again.
    @Test func aModuleOpensInPlaceAndLeadsBack() async throws {
        let controller = await openDropdown()
        try press("alpha", in: controller)
        #expect(await waitUntil { self.alpha.isDetailOpen })
        #expect(await waitUntil { spoken(controller).contains("Graph of alpha") })
        try press("Open alpha", in: controller)
        #expect(await waitUntil { spoken(controller).contains("All of alpha") })
        #expect(controller.isCombinedDropdownShown && alpha.isDetailOpen && !beta.isSummaryOpen)
        try press("Back to Combined", in: controller)
        #expect(await waitUntil { spoken(controller).contains("Graph of alpha") })
        #expect(spoken(controller).contains("alpha, Expanded"))
        #expect(alpha.isDetailOpen && beta.isSummaryOpen)
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !self.alpha.isDetailOpen && !self.alpha.isSummaryOpen })
        // The next time every block is closed.
        controller.toggleCombinedDropdown()
        #expect(await waitUntil { self.alpha.isSummaryOpen })
        #expect(spoken(controller).contains("alpha, Collapsed"))
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !self.alpha.isSummaryOpen })
    }

    /// From CPU by its line about the GPU: back to CPU first, then to Combined. The GPU, which nothing else
    /// shows, runs only while it is on screen.
    @Test func aRelatedModuleLeadsBackTheWayItWasReached() async throws {
        alpha.relatedModules = [RelatedModule(sectionID: "beta", featureID: BetaID.id)]
        beta.relatedValue = "17%"
        settings.setEnabled(false, itemID: "b1")
        settings.combinedDropdownModules = [AlphaID.id]
        let controller = StatusBarController(
            features: [alpha, beta], settings: settings, sampler: Sampler(), activator: CombinedQuietActivator())
        controller.reload()
        await controller.waitForItems()
        controller.toggleCombinedDropdown()
        #expect(await waitUntil { self.alpha.isSummaryOpen })
        #expect(!beta.isRunning)
        try press("alpha", in: controller)
        #expect(await waitUntil { spoken(controller).contains("Open alpha") })
        try press("Open alpha", in: controller)
        #expect(await waitUntil { spoken(controller).contains("beta, 17%") })
        try press("beta, 17%", in: controller)
        #expect(await waitUntil { spoken(controller).contains("All of beta") })
        #expect(beta.isDetailOpen && beta.isRunning && !alpha.isDetailOpen)
        #expect(!spoken(controller).contains("Back to Combined"))
        try press("Back to alpha", in: controller)
        #expect(await waitUntil { spoken(controller).contains("Back to Combined") })
        #expect(alpha.isDetailOpen && !beta.isDetailOpen)
        try press("Back to Combined", in: controller)
        #expect(await waitUntil { spoken(controller).contains("Summary of alpha") })
        #expect(await waitUntil { !self.beta.isRunning })
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !self.alpha.isSummaryOpen })
    }

    /// 1.7.0's words for a list somebody emptied.
    @Test func withoutModulesItSaysWhereToChooseThem() {
        let host = NSHostingView(
            rootView: CombinedDropdownView(features: [], showModule: { _ in }, blockDidOpen: { _ in }))
        host.frame = CGRect(x: 0, y: 0, width: 320, height: 120)
        host.layoutSubtreeIfNeeded()
        let texts = AccessibilityElement(of: host).all.map(\.spoken).filter { !$0.isEmpty }
        #expect(texts == ["Combined", "Choose modules for this dropdown in Settings."])
    }
}
