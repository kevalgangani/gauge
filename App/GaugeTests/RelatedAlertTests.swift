import AppKit
import Foundation
import GaugeCore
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
    private let defaults: UserDefaults
    private let settings: SettingsStore
    private let main = MainFeature(itemIDs: ["main"])
    private let alert = AlertTarget(featureID: SideFeature.id, itemID: "side")

    init() {
        defaults = UserDefaults(suiteName: Self.suiteName) ?? .standard
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.RelatedAlertTests"

    private func controller(_ side: SideFeature) async -> StatusBarController {
        let controller = StatusBarController(
            features: [main, side], settings: settings, sampler: Sampler(), activator: QuietDropdownActivator())
        controller.reload()
        // New status items are placed in the menu bar on the next turns of the run loop.
        try? await Task.sleep(for: .milliseconds(300))
        return controller
    }

    private func close(_ controller: StatusBarController) async {
        controller.closeAllDropdowns(nil)
        #expect(await settles { !controller.isAnyDropdownOpen })
    }

    @Test func anAlertOpensTheModuleAtTheItemThatHasALineOfIt() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        #expect(controller.openDropdown(for: alert))
        #expect(await settles { side.isDetailOpen })
        #expect(controller.shownDropdownIDs == ["main"])
        // It opens on the module at once, not on the item's own first.
        #expect(main.openCount == 0)
        // Clicking another alert about it leaves it open.
        #expect(controller.openDropdown(for: alert))
        #expect(controller.shownDropdownIDs == ["main"])
        #expect(side.openCount == 1)
        await close(controller)
        #expect(await settles { side.closeCount == 1 })
        // The next click shows the item's own module again.
        controller.toggleDropdown(itemID: "main")
        #expect(await settles { main.isDetailOpen })
        #expect(side.openCount == 1)
        await close(controller)
        #expect(await settles { !main.isDetailOpen })
    }

    @Test func anAlertChangesTheDropdownThatIsAlreadyOpen() async {
        let side = SideFeature(itemIDs: ["side"], isShownByDefault: false)
        let controller = await controller(side)
        controller.toggleDropdown(itemID: "main")
        #expect(await settles { main.isDetailOpen })
        #expect(controller.openDropdown(for: alert))
        #expect(controller.shownDropdownIDs == ["main"])
        #expect(side.openCount == 1 && main.closeCount == 1)
        // And back, for one about the item's own module.
        #expect(controller.openDropdown(for: AlertTarget(featureID: MainFeature.id, itemID: "main")))
        #expect(main.openCount == 2 && side.closeCount == 1)
        await close(controller)
        #expect(await settles { main.closeCount == 2 })
    }

    @Test func itsOwnItemComesFirst() async {
        let side = SideFeature(itemIDs: ["side"])
        let controller = await controller(side)
        #expect(controller.openDropdown(for: alert))
        #expect(await settles { side.isDetailOpen })
        #expect(controller.shownDropdownIDs == ["side"])
        await close(controller)
        #expect(await settles { !side.isDetailOpen })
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
        #expect(await settles { side.isDetailOpen })
        #expect(controller.shownDropdownIDs == ["main"] && main.openCount == 0)
        #expect(controller.toggleDropdown(featureID: SideFeature.id))
        #expect(await settles { side.closeCount == 1 })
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
        #expect(await settles { report.hasShown })
        await close(controller)
        #expect(main.openCount == 0 && side.openCount == 0)
        controller.pause.toggle()
    }
}
