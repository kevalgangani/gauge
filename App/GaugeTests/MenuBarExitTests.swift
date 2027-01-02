import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import Gauge

/// Pins that Gauge never ends with items in the menu bar.
///
/// When a process does, macOS removes them one by one, and drawing the next one in the space the last
/// left can start the app again: Gauge comes back after Quit, and a test run leaves a copy of whichever
/// Debug build has the bundle id, with that build's settings.
@MainActor
@Suite(.showsNothing, .serialized)
final class MenuBarExitTests {
    private let defaults = TestDefaults().defaults
    private let settings: SettingsStore

    init() {
        settings = SettingsStore(defaults: defaults)
    }

    /// The app these tests run in, which XCTest ends without asking it.
    @Test func theTestHostTakesItsItemsAlong() {
        #expect(TestHost.controller?.isInMenuBar == true)
    }

    /// Every way to quit asks the delegate: the menus, ⌘Q, logging out, an update.
    @Test func aQuitLeavesTheMenuBarBeforeItAnswers() {
        let delegate = AppDelegate()
        let controller = delegate.settingsModel.controller
        controller.reload()
        #expect(controller.isInMenuBar)
        #expect(delegate.applicationShouldTerminate(NSApp) == .terminateLater)
        #expect(!controller.isInMenuBar)
    }

    /// Quitting takes them all out first, and nothing that still happens puts one back.
    @Test func quittingRemovesEveryItemForGood() {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        let controller = StatusBarController(
            features: [MainFeature(itemIDs: ["main"])], settings: settings, sampler: Sampler())
        controller.reload()
        #expect(controller.isInMenuBar)
        controller.leaveMenuBar()
        #expect(!controller.isInMenuBar)
        controller.reload()
        #expect(!controller.isInMenuBar)
    }

    /// Where the user dragged an item, which macOS can forget when the item is removed.
    @Test func quittingKeepsTheItemsPlaces() throws {
        let controller = StatusBarController(
            features: [MainFeature(itemIDs: ["main"])], settings: settings, sampler: Sampler())
        controller.reload()
        let name = try #require(controller.entries["main"]?.statusItem.autosaveName)
        let key = "NSStatusItem Preferred Position \(name)"
        UserDefaults.standard.set(420, forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        controller.leaveMenuBar()
        #expect(UserDefaults.standard.integer(forKey: key) == 420)
    }

    /// The app has one controller for as long as it runs, but tests drop theirs, on any thread. macOS crashes
    /// the app when it shows an item on another display that was let go of on such a thread while it was
    /// still in the menu bar. So the items are taken out first.
    @Test func aControllerThatGoesTakesItsItemsAlong() async {
        final class Holder: @unchecked Sendable { var controllers: [StatusBarController] = [] }
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        settings.spacerIDs = ["spacer"]
        let holder = Holder()
        holder.controllers = [[MainFeature(itemIDs: ["main"])], []].map { (features: [any Feature]) in
            let empty = SettingsStore(defaults: TestDefaults().defaults)
            return StatusBarController(
                features: features, settings: features.isEmpty ? empty : settings, sampler: Sampler())
        }
        for controller in holder.controllers { controller.reload() }
        // Kept, to see what becomes of them.
        let items = holder.controllers.flatMap { controller in
            controller.entries.values.map(\.statusItem) + controller.spacers.values
                + [controller.combined?.statusItem, controller.fallback?.statusItem].compactMap(\.self)
        }
        #expect(items.count == 4)
        // One that was taken out keeps its window, but not on the screen.
        #expect(items.allSatisfy { $0.button?.window?.isVisible == true })
        await Task.detached { holder.controllers = [] }.value
        #expect(await waitUntil { items.allSatisfy { $0.button?.window?.isVisible == false } })
    }

    @Test func quittingRemovesTheFallbackItemToo() {
        let controller = StatusBarController(features: [], settings: settings, sampler: Sampler())
        controller.reload()
        #expect(controller.isInMenuBar)
        controller.leaveMenuBar()
        #expect(!controller.isInMenuBar)
    }
}
