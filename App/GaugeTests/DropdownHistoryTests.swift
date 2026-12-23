import AppKit
import Foundation
import GaugeCore
import GaugeUI
import HistoryKit
import Testing

@testable import Gauge

/// Pins that a dropdown has recorded history only while it is open: a popover keeps its views when it
/// closes, so a graph left on a recorded range would read the store until Gauge quits.
@MainActor
@Suite(.serialized)
final class DropdownHistoryTests {
    private let defaults: UserDefaults
    private let settings: SettingsStore
    private let recorder = HistoryRecorder(sources: [], isEnabled: true) { EmptyHistoryStore() }

    init() throws {
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        recorder.stop()
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.DropdownHistoryTests"

    private let main = HistoryTestFeature(itemIDs: ["main"])
    private let side = OtherHistoryTestFeature(itemIDs: ["side"])

    private func makeController() async -> StatusBarController {
        recorder.start(sampler: Sampler())
        _ = await recorder.points(seriesKeys: [], range: .hour)
        let controller = StatusBarController(
            features: [main, side], settings: settings, sampler: Sampler(), historyRecorder: recorder,
            historyWindow: HistoryWindowController(presence: .quiet()), activator: QuietDropdownActivator())
        controller.reload()
        #expect(await controller.itemsArePlaced())
        return controller
    }

    @Test func aClosedDropdownHasNoHistory() async {
        let controller = await makeController()
        for _ in 0..<2 {
            controller.toggleDropdown(itemID: "main")
            #expect(await settles { main.historyRead == HistoryTestFeature.id })
            controller.closeAllDropdowns(nil)
            #expect(await settles { main.historyRead == nil })
        }
        // Settings changing something else doesn't put it back.
        controller.reload()
        #expect(controller.entries["main"]?.popoverContent.content.rootView.history == nil)
    }

    /// Closed on another module, the item's own comes back into the dropdown, without history too.
    @Test func aDropdownClosedOnAnotherModuleHasNoneEither() async {
        let controller = await makeController()
        controller.toggleDropdown(itemID: "main")
        #expect(await settles { main.historyRead == HistoryTestFeature.id })
        controller.showModule(OtherHistoryTestFeature.id, inDropdownOf: "main")
        #expect(await settles { side.historyRead == OtherHistoryTestFeature.id })
        controller.closeAllDropdowns(nil)
        #expect(await settles { controller.moduleShown(inDropdownOf: "main") === main })
        #expect(controller.entries["main"]?.popoverContent.content.rootView.history == nil)
        // The next click draws the item's own dropdown, not only tells its module so.
        #expect(await settles { side.historyRead == nil })
        controller.toggleDropdown(itemID: "main")
        #expect(await settles { main.historyRead == HistoryTestFeature.id })
        #expect(side.historyRead == nil)
        controller.closeAllDropdowns(nil)
        #expect(await settles { !controller.isAnyDropdownOpen })
    }

    @Test func theCombinedDropdownHasNoneOnceClosed() async throws {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        let controller = await makeController()
        let combined = try #require(controller.combined)
        controller.toggleCombinedDropdown()
        controller.showModuleInCombined(main)
        #expect(await settles { main.historyRead == HistoryTestFeature.id })
        controller.closeAllDropdowns(nil)
        #expect(await settles { main.historyRead == nil })
        #expect(combined.popoverContent.content.rootView.history == nil)
    }

    /// After a rebuild that waits for the open dropdown, that dropdown still has the history of the
    /// module it shows, not of the item's own.
    @Test func theModuleShownInPlaceKeepsItsHistory() async {
        let controller = await makeController()
        controller.toggleDropdown(itemID: "main")
        controller.showModule(OtherHistoryTestFeature.id, inDropdownOf: "main")
        #expect(await settles { side.historyRead == OtherHistoryTestFeature.id })
        controller.reload()
        #expect(
            controller.entries["main"]?.popoverContent.content.rootView.history?.feature
                == OtherHistoryTestFeature.id)
        controller.closeAllDropdowns(nil)
        #expect(await settles { !controller.isAnyDropdownOpen })
    }
}
