import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins that a dropdown has recorded history only while it is open: a popover keeps its views when it
/// closes, so a graph left on a recorded range would read the store until Gauge quits.
@MainActor
@Suite(.showsNothing, .serialized)
final class DropdownHistoryTests {
    private let defaults = TestDefaults().defaults
    private let settings: SettingsStore
    private let recorder = HistoryRecorder(sources: [], isEnabled: true) { EmptyHistoryStore() }

    init() throws {
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        recorder.stop()
    }

    private let main = HistoryTestFeature(itemIDs: ["main"])
    private let side = OtherHistoryTestFeature(itemIDs: ["side"])

    private func makeController() async -> StatusBarController {
        recorder.start(sampler: Sampler())
        _ = await recorder.points(seriesKeys: [], range: .hour)
        let controller = StatusBarController(
            features: [main, side], settings: settings, sampler: Sampler(), historyRecorder: recorder,
            historyWindow: HistoryWindowController(presence: .quiet()), activator: QuietActivator())
        controller.reload()
        await controller.waitForItems()
        return controller
    }

    @Test func aClosedDropdownHasNoHistory() async {
        let controller = await makeController()
        for _ in 0..<2 {
            controller.toggleDropdown(itemID: "main")
            #expect(await waitUntil { main.historyRead == HistoryTestFeature.id })
            controller.closeAllDropdowns(nil)
            #expect(await waitUntil { main.historyRead == nil })
        }
        // Settings changing something else doesn't put it back.
        controller.reload()
        #expect(controller.entries["main"]?.popoverContent.content.rootView.history == nil)
    }

    /// Closed on another module, the item's own comes back into the dropdown, without history too.
    @Test func aDropdownClosedOnAnotherModuleHasNoneEither() async {
        let controller = await makeController()
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.historyRead == HistoryTestFeature.id })
        controller.showModule(OtherHistoryTestFeature.id, inDropdownOf: "main")
        #expect(await waitUntil { side.historyRead == OtherHistoryTestFeature.id })
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { controller.moduleShown(inDropdownOf: "main") === main })
        #expect(controller.entries["main"]?.popoverContent.content.rootView.history == nil)
        // The next click draws the item's own dropdown, not only tells its module so.
        #expect(await waitUntil { side.historyRead == nil })
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { main.historyRead == HistoryTestFeature.id })
        #expect(side.historyRead == nil)
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !controller.isAnyDropdownOpen })
    }

    @Test func theCombinedDropdownHasNoneOnceClosed() async throws {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        let controller = await makeController()
        let combined = try #require(controller.combined)
        controller.toggleCombinedDropdown()
        controller.showModuleInCombined(main)
        #expect(await waitUntil { main.historyRead == HistoryTestFeature.id })
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { main.historyRead == nil })
        #expect(combined.popoverContent.content.rootView.history == nil)
    }

    /// After a rebuild that waits for the open dropdown, that dropdown still has the history of the
    /// module it shows, not of the item's own.
    @Test func theModuleShownInPlaceKeepsItsHistory() async {
        let controller = await makeController()
        controller.toggleDropdown(itemID: "main")
        controller.showModule(OtherHistoryTestFeature.id, inDropdownOf: "main")
        #expect(await waitUntil { side.historyRead == OtherHistoryTestFeature.id })
        controller.reload()
        #expect(
            controller.entries["main"]?.popoverContent.content.rootView.history?.feature
                == OtherHistoryTestFeature.id)
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !controller.isAnyDropdownOpen })
    }

    /// Settings keeps its views when its window closes, and a graph reads its range every minute for as long
    /// as it has the history.
    @Test func thePreviewInSettingsHasNoneWhileNobodySeesIt() async throws {
        let controller = await makeController()
        let model = SettingsModel(
            features: controller.features, settings: settings, sampler: controller.sampler, controller: controller,
            historyRecorder: recorder)
        let module = try #require(model.modules.first { $0.id == HistoryTestFeature.id })
        var isCovered = false
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(
            rootView: DropdownPreview(model: model, module: module, canBeSeen: { $0.isVisible && !isCovered }))
        defer { window.close() }
        for _ in 0..<2 {
            window.orderFrontRegardless()
            #expect(await waitUntil(each: window.layOut) { main.historyRead == HistoryTestFeature.id })
            window.close()
            #expect(await waitUntil(each: window.layOut) { main.historyRead == nil })
        }
        window.orderFrontRegardless()
        #expect(await waitUntil(each: window.layOut) { main.historyRead == HistoryTestFeature.id })
        isCovered = true
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        #expect(await waitUntil(each: window.layOut) { main.historyRead == nil })
    }
}
