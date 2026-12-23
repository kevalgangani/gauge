import AppKit
import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins which features the status bar starts: only available ones with a shown item.
///
/// Serialized because every test shares one stable defaults suite (a UUID suite would leave a
/// new file in ~/Library/Preferences on every run). Each test clears it in `init` and `deinit`.
@MainActor
@Suite(.serialized)
final class StatusBarControllerTests {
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

    private nonisolated static let suiteName = "test.gauge.StatusBarControllerTests"

    private func controller(_ features: [any Feature]) -> StatusBarController {
        StatusBarController(features: features, settings: settings, sampler: Sampler())
    }

    @Test func unavailableFeatureIsNeverStarted() {
        let feature = RecordingFeature(isAvailable: false, defaultEnabled: true)
        controller([feature]).reload()
        #expect(feature.startCount == 0)
    }

    @Test func featureWithEveryItemHiddenIsNeverStarted() {
        let feature = RecordingFeature(isAvailable: true, defaultEnabled: false)
        controller([feature]).reload()
        #expect(feature.startCount == 0)
        #expect(feature.stopCount == 0)
    }

    @Test func shownFeatureStartsOnceAndStopsWhenHidden() {
        let feature = RecordingFeature(isAvailable: true, defaultEnabled: true)
        let controller = controller([feature])
        controller.reload()
        controller.reload()
        #expect(feature.startCount == 1)
        settings.setEnabled(false, itemID: RecordingFeature.itemID)
        controller.reload()
        #expect(feature.stopCount == 1)
    }

    /// macOS puts each new status item to the left of the existing ones, so the items are
    /// created right to left: the last item first, the first item (CPU's) last.
    @Test func createsItemsRightToLeftSoTheyReadInFeatureOrder() {
        let controller = controller([
            ItemsFeature(itemIDs: ["a1", "a2"]), ItemsFeature(itemIDs: ["b1"]),
        ])
        controller.reload()
        #expect(controller.displayedItemIDs == ["a1", "a2", "b1"])
        #expect(controller.creationLog == ["b1", "a2", "a1"])
    }

    /// Every rebuild logs its items; the log must not grow for as long as Gauge runs.
    @Test func creationLogKeepsOnlyTheLatestItems() {
        let controller = controller([ItemsFeature(itemIDs: ["a1", "a2"])])
        for round in 0..<StatusBarController.creationLogLimit {
            settings.setEnabled(round.isMultiple(of: 2), itemID: "a1")
            controller.reload()
        }
        #expect(controller.creationLog.count == StatusBarController.creationLogLimit)
        #expect(controller.creationLog.last == "a2")
    }

    /// Turning an item on later rebuilds every item, so it lands in its place, not at the left.
    @Test func turningAnItemOnLaterRebuildsAllItemsInOrder() {
        let controller = controller([
            ItemsFeature(itemIDs: ["a1", "a2"]), ItemsFeature(itemIDs: ["b1"]),
        ])
        settings.setEnabled(false, itemID: "a1")
        controller.reload()
        #expect(controller.creationLog == ["b1", "a2"])
        settings.setEnabled(true, itemID: "a1")
        controller.reload()
        #expect(controller.displayedItemIDs == ["a1", "a2", "b1"])
        #expect(controller.creationLog == ["b1", "a2", "b1", "a2", "a1"])
    }

    /// Items follow the order saved in Settings, across features, and still skip hidden ones.
    @Test func showsItemsInTheSavedOrder() {
        let controller = controller([
            ItemsFeature(itemIDs: ["a1", "a2"]), ItemsFeature(itemIDs: ["b1"]),
        ])
        settings.menuBarOrder = ["b1", "a2", "a1"]
        settings.setEnabled(false, itemID: "a2")
        controller.reload()
        #expect(controller.displayedItemIDs == ["b1", "a1"])
        #expect(controller.creationLog == ["a1", "b1"])
    }

    /// A new order rebuilds the items, even though the same ones are shown.
    @Test func changingTheOrderRebuildsTheItems() {
        let controller = controller([ItemsFeature(itemIDs: ["a1", "a2"])])
        controller.reload()
        settings.menuBarOrder = ["a2", "a1"]
        controller.reload()
        #expect(controller.displayedItemIDs == ["a2", "a1"])
        #expect(controller.creationLog == ["a2", "a1", "a1", "a2"])
    }

    @Test func reloadWithTheSameItemsKeepsTheStatusItems() {
        let controller = controller([ItemsFeature(itemIDs: ["a1", "a2"])])
        controller.reload()
        settings.setStyle(.ring, itemID: "a1")
        controller.reload()
        #expect(controller.creationLog == ["a2", "a1"])
    }

    /// Opening one dropdown closes any other, so two are never open at once.
    @Test func openingADropdownClosesTheOtherOne() async {
        let controller = StatusBarController(
            features: [ItemsFeature(itemIDs: ["a1", "a2"])], settings: settings, sampler: Sampler(),
            activator: QuietActivator())
        controller.reload()
        await controller.waitForItems()
        controller.toggleDropdown(itemID: "a1")
        #expect(await settles { controller.shownDropdownIDs == ["a1"] })
        controller.toggleDropdown(itemID: "a2")
        #expect(await settles { controller.shownDropdownIDs == ["a2"] })
        controller.toggleDropdown(itemID: "a2")
    }

    /// A device coming or going while a dropdown is open waits for it to close, instead of
    /// rebuilding the menu bar under it and closing it.
    @Test func itemsChangingWhileADropdownIsOpenWaitForItToClose() async {
        let feature = ItemsFeature(itemIDs: ["a1", "a2"], present: ["a1"])
        let controller = StatusBarController(
            features: [feature], settings: settings, sampler: Sampler(), activator: QuietActivator())
        controller.reload()
        await controller.waitForItems()
        controller.toggleDropdown(itemID: "a1")
        #expect(await settles { controller.shownDropdownIDs == ["a1"] })
        feature.present = ["a1", "a2"]
        feature.itemsChanged()
        #expect(controller.shownDropdownIDs == ["a1"])
        #expect(controller.displayedItemIDs == ["a1"])
        controller.toggleDropdown(itemID: "a1")
        #expect(await settles { controller.displayedItemIDs == ["a1", "a2"] })
    }

    /// Waits up to two seconds, letting the run loop turn, for `condition` to hold.
    private func settles(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    @Test func itemsThatAreNotPresentAreNotShown() {
        let controller = controller([ItemsFeature(itemIDs: ["a1", "a2"], present: ["a1"])])
        controller.reload()
        #expect(controller.displayedItemIDs == ["a1"])
    }

    /// A feature keeps running while an enabled item is away, so it notices the item return.
    @Test func featureRunsWhileAnItemIsEnabledButNotPresent() {
        let feature = RecordingFeature(isAvailable: true, defaultEnabled: true, isPresent: false)
        let controller = controller([feature])
        controller.reload()
        #expect(feature.startCount == 1)
        #expect(controller.displayedItemIDs.isEmpty)
    }

    @Test func itemsChangeReloadsTheMenuBar() {
        let feature = ItemsFeature(itemIDs: ["a1", "a2"], present: ["a1"])
        let controller = controller([feature])
        var changes = 0
        controller.onItemsChange = { changes += 1 }
        controller.reload()
        feature.present = ["a1", "a2"]
        feature.itemsChanged()
        #expect(controller.displayedItemIDs == ["a1", "a2"])
        #expect(changes == 1)
    }

    // MARK: - Instances

    /// Settings saved before instances (CPU on as a graph, order CPU then Memory) show the
    /// same items in the same order.
    @Test func earlierSettingsShowTheSameItemsInOrder() {
        defaults.set(true, forKey: "item.a1.enabled")
        defaults.set("graph", forKey: "item.a1.style")
        defaults.set(["a1", "a2"], forKey: "menuBar.order")
        let controller = controller([ItemsFeature(itemIDs: ["a2", "a1"])])
        controller.reload()
        #expect(controller.displayedItemIDs == ["a1", "a2"])
    }

    /// Each instance gets its own status item; each opens the item's one dropdown.
    @Test func showsEveryInstanceOfAnItem() async {
        settings.setInstanceIDs(["a1", "a1#2"], templateID: "a1")
        settings.menuBarOrder = ["a1#2", "a2", "a1"]
        let controller = StatusBarController(
            features: [ItemsFeature(itemIDs: ["a1", "a2"])], settings: settings, sampler: Sampler(),
            activator: QuietActivator())
        controller.reload()
        #expect(controller.displayedItemIDs == ["a1#2", "a2", "a1"])
        await controller.waitForItems()
        controller.toggleDropdown(itemID: "a1#2")
        #expect(await settles { controller.shownDropdownIDs == ["a1#2"] })
        controller.toggleDropdown(itemID: "a1#2")
    }

    /// VoiceOver tells an item's extra instances apart by their style: "Item, Ring".
    @Test func extraInstancesAreReadWithTheirStyle() throws {
        settings.setInstanceIDs(["a1", "a1#2"], templateID: "a1")
        settings.setStyle(.ring, itemID: "a1#2")
        let controller = controller([ItemsFeature(itemIDs: ["a1"])])
        controller.reload()
        let first = try #require(controller.entries["a1"]?.statusItem.button)
        let extra = try #require(controller.entries["a1#2"]?.statusItem.button)
        #expect(first.accessibilityLabel() == "Item")
        #expect(extra.accessibilityLabel() == "Item, Ring")
        settings.setStyle(.bar, itemID: "a1#2")
        controller.reload()
        #expect(extra.accessibilityLabel() == "Item, Bar")
    }

    @Test func aModuleThatIsOffShowsNothingAndStops() {
        let feature = RecordingFeature(isAvailable: true, defaultEnabled: true)
        let controller = controller([feature])
        controller.reload()
        settings.setModuleEnabled(false, RecordingFeature.id)
        controller.reload()
        #expect(controller.displayedItemIDs.isEmpty)
        #expect(feature.stopCount == 1)
        settings.setModuleEnabled(true, RecordingFeature.id)
        controller.reload()
        #expect(controller.displayedItemIDs == [RecordingFeature.itemID])
        #expect(feature.startCount == 2)
    }

    /// A spacer is a blank, fixed-width item in its place, read by VoiceOver as "Spacer".
    @Test func spacersAreBlankFixedWidthItems() throws {
        settings.spacerIDs = ["spacer"]
        settings.setSpacerWidth(.narrow, id: "spacer")
        settings.menuBarOrder = ["a1", "spacer", "a2"]
        let controller = controller([ItemsFeature(itemIDs: ["a1", "a2"])])
        controller.reload()
        #expect(controller.displayedItemIDs == ["a1", "spacer", "a2"])
        #expect(controller.creationLog == ["a2", "spacer", "a1"])
        let spacer = try #require(controller.spacerItem(id: "spacer"))
        #expect(spacer.length == 8)
        #expect(spacer.button?.action == nil)
        #expect(spacer.button?.accessibilityLabel() == "Spacer")
    }
}

/// An available feature showing the given items, all on by default.
@MainActor
private final class ItemsFeature: Feature {
    static let id: FeatureID = "items"
    static let displayName: LocalizedStringResource = "Items"
    static let symbolName = "circle"

    let isAvailable = true
    private let itemIDs: [String]
    /// Ids of the items that are present; nil means all of them.
    var present: Set<String>?
    private var onItemsChange: (@MainActor () -> Void)?

    init(itemIDs: [String], present: Set<String>? = nil) {
        self.itemIDs = itemIDs
        self.present = present
    }

    var menuBarItems: [MenuBarItem] {
        itemIDs.map { id in
            MenuBarItem(
                id: id, title: "Item", caption: "Item", symbolName: Self.symbolName, tint: .gray,
                defaultEnabled: true, isPresent: present?.contains(id) ?? true,
                reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        }
    }

    func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) {
        onItemsChange = onChange
    }

    /// Tells the observer the items changed, as a feature does when a device comes or goes.
    func itemsChanged() {
        onItemsChange?()
    }

    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}

/// A feature that counts `start` and `stop` calls.
@MainActor
private final class RecordingFeature: Feature {
    static let id: FeatureID = "recording"
    static let displayName: LocalizedStringResource = "Recording"
    static let symbolName = "circle"
    static let itemID = "recording.item"

    let isAvailable: Bool
    private let defaultEnabled: Bool
    private let isPresent: Bool
    private(set) var startCount = 0
    private(set) var stopCount = 0

    init(isAvailable: Bool, defaultEnabled: Bool, isPresent: Bool = true) {
        self.isAvailable = isAvailable
        self.defaultEnabled = defaultEnabled
        self.isPresent = isPresent
    }

    var menuBarItems: [MenuBarItem] {
        let item = MenuBarItem(
            id: Self.itemID, title: Self.displayName, caption: Self.displayName,
            symbolName: Self.symbolName, tint: .gray, defaultEnabled: defaultEnabled,
            isPresent: isPresent,
            reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        return [item]
    }

    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) { startCount += 1 }
    func stop() { stopCount += 1 }
    func detailDidOpen() {}
    func detailDidClose() {}
}

/// Opens dropdowns without activating the test host or moving focus.
@MainActor
private final class QuietActivator: DropdownActivating {
    func activateApp() {}
    func makeKey(_ window: NSWindow?) {}
    func returnFocus() {}
}
