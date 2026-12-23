import Foundation
import GaugeCore
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins how Settings reorders the menu bar: the list it shows, what a move saves, and the
/// menu bar following it.
///
/// Serialized because every test shares one stable defaults suite (a UUID suite would leave a
/// new file in ~/Library/Preferences on every run). Each test clears it in `init` and `deinit`.
@MainActor
@Suite(.serialized)
final class MenuBarOrderSettingsTests {
    private let defaults: UserDefaults
    private let settings: SettingsStore
    private var controller: StatusBarController?

    init() throws {
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.MenuBarOrderSettingsTests"

    private func makeModel(_ features: [any Feature]? = nil) -> SettingsModel {
        let sampler = Sampler()
        let features =
            features ?? [OrderItemsFeature(itemIDs: ["cpu", "memory"]), OtherOrderFeature()]
        let controller = StatusBarController(features: features, settings: settings, sampler: sampler)
        self.controller = controller
        return SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
    }

    @Test func listsItemsInFeatureOrderUntilMoved() {
        #expect(makeModel().entries.map(\.id) == ["cpu", "memory", "network"])
    }

    @Test func listsItemsInTheSavedOrder() {
        settings.menuBarOrder = ["network", "cpu"]
        #expect(makeModel().entries.map(\.id) == ["network", "cpu", "memory"])
    }

    @Test func movingAnItemSavesTheOrderAndUpdatesTheMenuBar() throws {
        let model = makeModel()
        model.moveItem("network", onto: "cpu")
        #expect(model.entries.map(\.id) == ["network", "cpu", "memory"])
        #expect(settings.menuBarOrder == ["network", "cpu", "memory"])
        #expect(try #require(controller).displayedItemIDs == ["network", "cpu", "memory"])
    }

    /// Items of a module that is off keep their place in the list, so turning it on shows
    /// them where they were put.
    @Test func itemsOfAModuleThatIsOffKeepTheirPlace() throws {
        let model = makeModel([OrderItemsFeature(itemIDs: ["cpu", "memory"]), OtherOrderFeature()])
        model.setModuleEnabled(false, OtherOrderFeature.id)
        model.moveItem("network", onto: "cpu")
        #expect(model.instances.map(\.id) == ["network", "cpu", "memory"])
        #expect(try #require(controller).displayedItemIDs == ["cpu", "memory"])
        model.setModuleEnabled(true, OtherOrderFeature.id)
        #expect(try #require(controller).displayedItemIDs == ["network", "cpu", "memory"])
    }

    @Test func movingAnItemToAnIndexSavesTheOrder() throws {
        let model = makeModel()
        model.moveItem("cpu", to: 2)
        #expect(model.entries.map(\.id) == ["memory", "network", "cpu"])
        #expect(settings.menuBarOrder == ["memory", "network", "cpu"])
        #expect(try #require(controller).displayedItemIDs == ["memory", "network", "cpu"])
    }

    @Test func movingAnUnknownItemChangesNothing() {
        let model = makeModel()
        model.moveItem("battery", onto: "cpu")
        #expect(model.entries.map(\.id) == ["cpu", "memory", "network"])
        #expect(settings.menuBarOrder.isEmpty)
    }

    /// A device item that appears later joins the list at the end; the others keep their order.
    @Test func refreshEntriesPicksUpNewItems() {
        let feature = OrderItemsFeature(itemIDs: ["cpu", "memory"])
        let model = makeModel([feature, OtherOrderFeature()])
        model.moveItem("network", to: 0)
        feature.itemIDs.append("headset")
        model.refreshEntries()
        #expect(model.entries.map(\.id) == ["network", "cpu", "memory", "headset"])
        #expect(model.isEnabled(feature.menuBarItems[2]))
        #expect(model.instances.map(\.id) == ["network", "cpu", "memory", "headset"])
    }

    /// Every available feature is a module, in feature order; a device-only one too.
    @Test func everyAvailableFeatureIsAModule() {
        let pageless = OrderItemsFeature(itemIDs: ["device"], hasSettingsPage: false)
        let model = makeModel([OtherOrderFeature(), pageless])
        #expect(model.modules.map(\.id) == [OtherOrderFeature.id, OrderItemsFeature.id])
        #expect(model.modules[1].templates.isEmpty)
    }

    // MARK: - Instances

    /// Settings saved before instances: CPU on as a graph, order CPU then Memory, load as the
    /// same single items in the same order, with nothing rewritten.
    @Test func earlierSettingsLoadAsTheSameItems() throws {
        defaults.set(true, forKey: "item.cpu.enabled")
        defaults.set("graph", forKey: "item.cpu.style")
        defaults.set(["cpu", "memory"], forKey: "menuBar.order")
        let model = makeModel([OrderItemsFeature(itemIDs: ["memory", "cpu"])])
        #expect(model.instances.map(\.id) == ["cpu", "memory"])
        #expect(model.options(instanceID: "cpu")?.style == .graph)
        model.updateMenuBar()
        #expect(try #require(controller).displayedItemIDs == ["cpu", "memory"])
        #expect(defaults.object(forKey: "item.cpu.instances") == nil)
    }

    @Test func addingAnInstanceShowsItWhereItWasDropped() throws {
        let model = makeModel()
        let module = try #require(model.modules.first)
        let item = try #require(model.entry(id: "cpu")).item
        let id = model.addInstance(of: item, style: .ring, at: 1, in: module)
        #expect(id == "cpu#2")
        #expect(model.instances.map(\.id) == ["cpu", "cpu#2", "memory", "network"])
        #expect(model.options(instanceID: "cpu#2")?.style == .ring)
        #expect(model.options(instanceID: "cpu")?.style == .value)
        #expect(settings.menuBarOrder == ["cpu", "cpu#2", "memory", "network"])
        #expect(try #require(controller).displayedItemIDs == ["cpu", "cpu#2", "memory", "network"])
        #expect(model.items(of: module).map(\.id) == ["cpu", "cpu#2", "memory"])
    }

    @Test func removingAnInstanceForgetsItsOwnSettings() throws {
        let model = makeModel()
        let module = try #require(model.modules.first)
        let item = try #require(model.entry(id: "cpu")).item
        model.addInstance(of: item, style: .ring, at: 0, in: module)
        model.setShowValue(true, instanceID: "cpu#2")
        model.removeInstance("cpu#2")
        #expect(model.instances.map(\.id) == ["cpu", "memory", "network"])
        #expect(!settings.showValue(itemID: "cpu#2"))
        #expect(try #require(controller).displayedItemIDs == ["cpu", "memory", "network"])
        model.removeInstance("cpu")
        #expect(!model.isEnabled(item))
        #expect(try #require(controller).displayedItemIDs == ["memory", "network"])
    }

    /// Removing an item's last instance turns it off, as its switch does, keeping its look:
    /// turned on or added again, it comes back as it was.
    @Test func removingTheOnlyInstanceKeepsItsLook() throws {
        let model = makeModel()
        let module = try #require(model.modules.first)
        let item = try #require(model.entry(id: "cpu")).item
        let look = MenuBarAppearance(color: RGBAColor(red: 1, green: 0, blue: 0), graphWidth: .wide)
        model.setStyle(.graph, instanceID: "cpu")
        model.setShowValue(true, instanceID: "cpu")
        model.setAppearance(look, instanceID: "cpu")
        model.removeInstance("cpu")
        #expect(!model.isEnabled(item))
        model.setEnabled(true, item)
        #expect(model.options(instanceID: "cpu")?.style == .graph)
        #expect(settings.showValue(itemID: "cpu"))
        #expect(settings.appearance(itemID: "cpu") == look)
        model.removeInstance("cpu")
        model.addInstance(of: item, style: .graph, at: 0, in: module)
        #expect(settings.showValue(itemID: "cpu"))
        #expect(settings.appearance(itemID: "cpu") == look)
    }

    @Test func movingAnInstanceAmongItsModulesItems() throws {
        let model = makeModel()
        let module = try #require(model.modules.first)
        model.moveInstance("cpu", to: 1, in: module)
        #expect(model.instances.map(\.id) == ["memory", "cpu", "network"])
    }

    /// A module turned off leaves the menu bar and stops; on again, its instances come back.
    @Test func turningAModuleOffAndOnRestoresItsInstances() throws {
        let feature = CountingFeature()
        let model = makeModel([feature, OtherOrderFeature()])
        let module = try #require(model.modules.first)
        model.addInstance(of: try #require(model.entry(id: "counted")).item, style: .bar, at: 9, in: module)
        #expect(feature.isRunning)
        model.setModuleEnabled(false, CountingFeature.id)
        #expect(!feature.isRunning)
        #expect(try #require(controller).displayedItemIDs == ["network"])
        #expect(!model.isModuleEnabled(CountingFeature.id))
        model.setModuleEnabled(true, CountingFeature.id)
        #expect(feature.isRunning)
        #expect(try #require(controller).displayedItemIDs == ["counted", "counted#2", "network"])
    }

    @Test func spacersAreAddedResizedAndRemoved() throws {
        let model = makeModel()
        let module = try #require(model.modules.first)
        #expect(model.addSpacer() == "spacer")
        #expect(model.instances.last?.id == "spacer")
        model.moveItem("spacer", to: 1)
        #expect(model.instances.map(\.id) == ["cpu", "spacer", "memory", "network"])
        #expect(model.items(of: module).map(\.id) == ["cpu", "memory"])
        let controller = try #require(controller)
        #expect(controller.displayedItemIDs == ["cpu", "spacer", "memory", "network"])
        #expect(controller.spacerItem(id: "spacer")?.length == 16)
        model.setSpacerWidth(.wide, id: "spacer")
        #expect(controller.spacerItem(id: "spacer")?.length == 24)
        #expect(model.addSpacer() == "spacer#2")
        #expect(model.instances.last?.id == "spacer#2")
        model.removeInstance("spacer")
        #expect(model.instances.map(\.id) == ["cpu", "memory", "network", "spacer#2"])
        #expect(controller.spacerItem(id: "spacer") == nil)
    }

    @Test func instanceOptionsAreTheirOwnAndResetLeavesTheStyle() throws {
        let model = makeModel()
        let module = try #require(model.modules.first)
        let item = try #require(model.entry(id: "cpu")).item
        model.addInstance(of: item, style: .graph, at: 9, in: module)
        let look = MenuBarAppearance(color: RGBAColor(red: 1, green: 0, blue: 0), graphWidth: .wide)
        model.setAppearance(look, instanceID: "cpu#2")
        model.setShowValue(true, instanceID: "cpu#2")
        #expect(model.options(instanceID: "cpu#2")?.appearance == look)
        #expect(model.options(instanceID: "cpu")?.appearance == .standard)
        model.resetOptions(instanceID: "cpu#2")
        let reset = try #require(model.options(instanceID: "cpu#2"))
        #expect(reset.appearance == .standard && !reset.showValue && reset.style == .graph)
    }

    /// Turning an item off and on from Welcome restores the instances it had.
    @Test func welcomeSwitchesRestoreInstances() throws {
        let model = makeModel()
        let module = try #require(model.modules.first)
        let item = try #require(model.entry(id: "cpu")).item
        model.addInstance(of: item, style: .ring, at: 9, in: module)
        model.setEnabled(["cpu": false])
        #expect(!model.isEnabled(item))
        model.setEnabled(["cpu": true])
        #expect(model.instances.filter { $0.templateID == "cpu" }.map(\.id) == ["cpu", "cpu#2"])
    }

    @Test func dropIndexFollowsReadingOrder() {
        let frames = [
            CGRect(x: 0, y: 0, width: 40, height: 30), CGRect(x: 50, y: 0, width: 40, height: 30),
            CGRect(x: 0, y: 40, width: 40, height: 30),
        ]
        #expect(StripDrop.index(at: CGPoint(x: -5, y: 10), frames: frames) == 0)
        #expect(StripDrop.index(at: CGPoint(x: 30, y: 10), frames: frames) == 1)
        #expect(StripDrop.index(at: CGPoint(x: 200, y: 10), frames: frames) == 2)
        #expect(StripDrop.index(at: CGPoint(x: 5, y: 50), frames: frames) == 2)
        #expect(StripDrop.index(at: CGPoint(x: 100, y: 50), frames: frames) == 3)
        #expect(StripDrop.index(at: CGPoint(x: 0, y: 200), frames: frames) == 3)
    }
}

/// A second module with one item, "network".
@MainActor
private final class OtherOrderFeature: Feature {
    static let id: FeatureID = "otherOrder"
    static let displayName: LocalizedStringResource = "Other"
    static let symbolName = "square"
    let isAvailable = true

    var menuBarItems: [MenuBarItem] {
        let item = MenuBarItem(
            id: "network", title: "Network", caption: "Net", symbolName: "square", tint: .gray,
            defaultEnabled: true, reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        return [item]
    }

    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}

/// A module with one item, "counted", that records whether it is running.
@MainActor
private final class CountingFeature: Feature {
    static let id: FeatureID = "counting"
    static let displayName: LocalizedStringResource = "Counting"
    static let symbolName = "circle"
    let isAvailable = true
    private(set) var isRunning = false

    var menuBarItems: [MenuBarItem] {
        let item = MenuBarItem(
            id: "counted", title: "Counted", caption: "Counted", symbolName: "circle", tint: .gray,
            defaultEnabled: true, reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        return [item]
    }

    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) { isRunning = true }
    func stop() { isRunning = false }
    func detailDidOpen() {}
    func detailDidClose() {}
}

/// An available feature showing the given items, all on by default.
@MainActor
private final class OrderItemsFeature: Feature {
    static let id: FeatureID = "orderItems"
    static let displayName: LocalizedStringResource = "Items"
    static let symbolName = "circle"

    let isAvailable = true
    var itemIDs: [String]
    private let hasSettingsPage: Bool

    init(itemIDs: [String], hasSettingsPage: Bool = true) {
        self.itemIDs = itemIDs
        self.hasSettingsPage = hasSettingsPage
    }

    var menuBarItems: [MenuBarItem] {
        itemIDs.map { id in
            MenuBarItem(
                id: id, title: "Item", caption: "Item", symbolName: "circle", tint: .gray,
                defaultEnabled: true, hasSettingsPage: hasSettingsPage,
                reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        }
    }

    var settingsPage: FeatureSettingsPage? {
        hasSettingsPage
            ? nil
            : FeatureSettingsPage(
                title: "Devices", symbolName: "headphones", tint: .blue, summary: "",
                content: AnyView(EmptyView()))
    }

    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
