import AppKit
import GaugeCore
import Testing

@testable import Gauge

/// Pins that Gauge never ends with items in the menu bar.
///
/// When a process does, macOS removes them one by one, and drawing the next one in the space the last
/// left can start the app again: Gauge comes back after Quit, and a test run leaves a copy of whichever
/// Debug build has the bundle id, with that build's settings.
@MainActor
@Suite(.serialized)
final class MenuBarExitTests {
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

    private nonisolated static let suiteName = "test.gauge.MenuBarExitTests"

    /// The app these tests run in, which XCTest ends without asking it.
    @Test func theTestHostTakesItsItemsAlong() {
        #expect(TestHostExit.controller?.isInMenuBar == true)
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

    @Test func quittingRemovesTheFallbackItemToo() {
        let controller = StatusBarController(features: [], settings: settings, sampler: Sampler())
        controller.reload()
        #expect(controller.isInMenuBar)
        controller.leaveMenuBar()
        #expect(!controller.isInMenuBar)
    }
}
