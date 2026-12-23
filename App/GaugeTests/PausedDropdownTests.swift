import AppKit
import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins which features hear that their dropdown opened and closed while monitoring is paused: only
/// those that go on then, and always both or neither.
@MainActor
@Suite(.serialized)
final class PausedDropdownTests {
    private let defaults: UserDefaults
    private let settings: SettingsStore

    init() {
        defaults = UserDefaults(suiteName: Self.suiteName) ?? .standard
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.PausedDropdownTests"

    private let main = MainFeature(itemIDs: ["main"])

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

    /// The Clock goes on while monitoring is paused, so it has to know that it is looked at.
    @Test func aFeatureThatGoesOnWhilePausedHearsOfItsDropdown() async {
        main.startsWhilePaused = true
        let controller = await controller(SideFeature(itemIDs: ["side"]))
        controller.pause.toggle()
        controller.toggleDropdown(itemID: "main")
        #expect(await settles { main.openCount == 1 })
        // Resumed while it is open, it still hears of the close, and only once.
        controller.pause.toggle()
        await close(controller)
        #expect(await settles { main.closeCount == 1 })
        #expect(main.openCount == 1)
    }

    @Test func pausingWhileADropdownIsOpenKeepsTheCallsBalanced() async {
        let controller = await controller(SideFeature(itemIDs: ["side"]))
        controller.toggleDropdown(itemID: "main")
        #expect(await settles { main.openCount == 1 })
        controller.pause.toggle()
        await close(controller)
        #expect(await settles { main.closeCount == 1 })
        // Opened while paused and closed after resuming, it hears of neither.
        controller.toggleDropdown(itemID: "main")
        #expect(await settles { controller.shownDropdownIDs == ["main"] })
        // Until macOS has reported the dropdown, while monitoring is still paused.
        try? await Task.sleep(for: .milliseconds(500))
        controller.pause.toggle()
        await close(controller)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(main.openCount == 1 && main.closeCount == 1)
    }

    /// Between a module that goes on while paused and one that doesn't, in one dropdown.
    @Test func swappingModulesWhilePausedKeepsTheCallsBalanced() async {
        main.startsWhilePaused = true
        let side = SideFeature(itemIDs: ["side"])
        let controller = await controller(side)
        controller.pause.toggle()
        controller.toggleDropdown(itemID: "main")
        #expect(await settles { main.openCount == 1 })
        controller.showModule(SideFeature.id, inDropdownOf: "main")
        #expect(main.closeCount == 1)
        #expect(side.openCount == 0)
        await close(controller)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(main.closeCount == 1 && side.closeCount == 0)
        controller.pause.toggle()
    }

    @Test func theCombinedDropdownTellsThemTheSameWay() {
        let clock = MainFeature(itemIDs: ["main"])
        clock.startsWhilePaused = true
        let side = SideFeature(itemIDs: ["side"])
        let lifecycle = CombinedDropdownLifecycle()
        lifecycle.open([clock, side], isPaused: true)
        #expect(clock.openCount == 1 && side.openCount == 0)
        lifecycle.focus(on: side, isPaused: true)
        #expect(clock.closeCount == 1 && side.openCount == 0)
        lifecycle.focus(on: clock, isPaused: true)
        #expect(clock.openCount == 2)
        lifecycle.close()
        #expect(clock.closeCount == 2 && side.closeCount == 0)
    }
}
