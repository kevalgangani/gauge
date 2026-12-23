import Foundation
import GaugeCore
import GaugeFeatures
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins the Welcome window's choices: which rows it lists, what they start as, and what
/// Continue writes.
///
/// Serialized because every test shares one stable defaults suite (a UUID suite would leave a
/// new file in ~/Library/Preferences on every run). Each test clears it in `init` and `deinit`.
@MainActor
@Suite(.serialized)
final class WelcomeModelTests {
    private let defaults: UserDefaults
    private let settings: SettingsStore
    private let loginItem = FakeLoginItem()

    init() throws {
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.WelcomeModelTests"
    private static let everyItem = ["cpu", "memory", "temperature", "fans", "network", "disk", "battery"]

    private var controller: StatusBarController?

    /// A Welcome model on a Mac whose available items are `itemIDs`.
    private func makeModel(
        items itemIDs: [String] = everyItem, hiding hidden: Set<String> = [], and others: [any Feature] = []
    ) -> WelcomeModel {
        let sampler = Sampler()
        let features: [any Feature] = [WelcomeItemsFeature(itemIDs: itemIDs)] + others
        let controller = StatusBarController(features: features, settings: settings, sampler: sampler)
        self.controller = controller
        let settingsModel = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        return WelcomeModel(
            settingsModel: settingsModel, settings: settings, loginItem: loginItem, unavailableItemIDs: hidden)
    }

    private func isOn(_ model: WelcomeModel, _ id: String) throws -> Bool {
        model.isOn(try #require(model.rows.first { $0.id == id }))
    }

    // MARK: Rows

    @Test func listsTheSevenItemsInMenuBarOrder() {
        #expect(makeModel().rows.map(\.id) == Self.everyItem)
    }

    @Test func firstLaunchTurnsOnCPUMemoryAndTemperatureOnly() throws {
        let model = makeModel()
        let turnedOn = model.rows.filter(model.isOn).map(\.id)
        #expect(turnedOn == ["cpu", "memory", "temperature"])
        #expect(model.launchAtLogin)
    }

    @Test func firstLaunchKeepsAChoiceAlreadySaved() throws {
        settings.setEnabled(true, itemID: "disk")
        settings.setEnabled(false, itemID: "cpu")
        let model = makeModel()
        #expect(try isOn(model, "disk"))
        #expect(try !isOn(model, "cpu"))
    }

    @Test func batteryRowIsLeftOutOnAMacWithoutABattery() {
        let model = makeModel(items: Self.everyItem.filter { $0 != "battery" })
        #expect(!model.rows.map(\.id).contains("battery"))
    }

    @Test func itemThatCannotBeReadIsListedUnavailableAndOff() throws {
        let model = makeModel(items: ["cpu", "memory", "network", "disk", "battery"])
        let fans = try #require(model.rows.first { $0.id == "fans" })
        let temperature = try #require(model.rows.first { $0.id == "temperature" })
        #expect(!fans.isAvailable)
        #expect(!temperature.isAvailable)
        #expect(!model.isOn(fans))
        // Temperature is on by default, but not where it can't be read.
        #expect(!model.isOn(temperature))
        #expect(String(localized: fans.subtitle) == "Not available on this Mac")
        #expect(String(localized: fans.title) == "Fans")
    }

    /// The colour comes from the module even where the whole module can't run.
    @Test func unavailableRowHasItsModulesColour() throws {
        let model = makeModel(items: ["cpu"], and: [MissingSensorsFeature()])
        for id in ["temperature", "fans"] {
            #expect(try #require(model.rows.first { $0.id == id }).tint == MissingSensorsFeature.tint, "\(id)")
        }
    }

    /// Each row names the module that really has its item; only hardware can be missing.
    @Test func everyItemNamesItsModule() {
        let owners = Dictionary(
            uniqueKeysWithValues: FeatureRegistry.makeAll(migrating: defaults).flatMap { feature in
                feature.menuBarItems.map { ($0.id, feature.featureID) }
            })
        for item in WelcomeItem.all {
            guard let owner = owners[item.id] else {
                #expect(["temperature", "fans", "battery"].contains(item.id), "\(item.id) is missing")
                continue
            }
            #expect(item.featureID == owner, "\(item.id)")
        }
    }

    @Test func unavailableRowIgnoresBeingTurnedOn() throws {
        let model = makeModel(items: ["cpu"])
        let fans = try #require(model.rows.first { $0.id == "fans" })
        model.setOn(true, fans)
        #expect(!model.isOn(fans))
    }

    @Test func overrideMakesAnItemUnavailableAndHidesTheBattery() throws {
        let model = makeModel(hiding: ["fans", "battery"])
        #expect(model.rows.map(\.id) == ["cpu", "memory", "temperature", "fans", "network", "disk"])
        #expect(try #require(model.rows.first { $0.id == "fans" }).isAvailable == false)
    }

    @Test func availableRowUsesTheItemsOwnTitleAndSymbol() throws {
        let cpu = try #require(makeModel().rows.first { $0.id == "cpu" })
        #expect(cpu.isAvailable)
        #expect(cpu.symbolName == "symbol.cpu")
        #expect(String(localized: cpu.subtitle) == "Load across all cores")
    }

    // MARK: Nothing selected

    @Test func saysSoWhenEveryItemIsOff() {
        let model = makeModel()
        #expect(!model.showsNothing)
        for row in model.rows { model.setOn(false, row) }
        #expect(model.showsNothing)
    }

    // MARK: Continue

    @Test func continueSavesTheChoicesShowsThemAndSetsTheFlag() throws {
        let model = makeModel()
        model.setOn(false, try #require(model.rows.first { $0.id == "memory" }))
        model.setOn(true, try #require(model.rows.first { $0.id == "disk" }))

        #expect(model.finish())

        #expect(settings.hasSeenWelcome)
        #expect(settings.isEnabled(itemID: "memory", default: true) == false)
        #expect(settings.isEnabled(itemID: "disk", default: false))
        // Every row is written, so later changes to an item's default don't move it.
        for id in Self.everyItem { #expect(defaults.object(forKey: "item.\(id).enabled") != nil) }
        #expect(controller?.displayedItemIDs == ["cpu", "temperature", "disk"])
    }

    @Test func continueDoesNotSaveAnUnavailableItem() {
        let model = makeModel(items: ["cpu"])
        #expect(model.finish())
        #expect(defaults.object(forKey: "item.fans.enabled") == nil)
    }

    @Test func continueRegistersTheLoginItem() {
        let model = makeModel()
        #expect(model.finish())
        #expect(loginItem.isEnabled)
        #expect(model.launchAtLoginError == nil)
    }

    @Test func continueLeavesTheLoginItemAloneWhenItAlreadyMatches() {
        let model = makeModel()
        model.launchAtLogin = false
        #expect(model.finish())
        #expect(loginItem.changes.isEmpty)
    }

    @Test func failedRegistrationTurnsTheToggleOffShowsTheErrorAndStaysOpen() {
        loginItem.error = FakeLoginItem.Failure()
        let model = makeModel()

        #expect(!model.finish())

        #expect(!model.launchAtLogin)
        #expect(model.launchAtLoginError == "Registration failed.")
        #expect(!settings.hasSeenWelcome)
        // With the toggle now off, Continue goes through.
        #expect(model.finish())
        #expect(settings.hasSeenWelcome)
    }

    @Test func changingTheToggleClearsTheError() {
        loginItem.error = FakeLoginItem.Failure()
        let model = makeModel()
        _ = model.finish()
        model.launchAtLogin = true
        #expect(model.launchAtLoginError == nil)
    }

    // MARK: Shown again

    @Test func shownAgainStartsFromTheCurrentSettings() throws {
        settings.hasSeenWelcome = true
        settings.setEnabled(false, itemID: "cpu")
        settings.setEnabled(true, itemID: "network")
        let model = makeModel()
        #expect(try !isOn(model, "cpu"))
        #expect(try isOn(model, "network"))
        // Not saved yet: the item's own default (on, for these test items), not Welcome's.
        #expect(try isOn(model, "disk"))
        #expect(!model.launchAtLogin)
    }

    @Test func shownAgainTurnsTheLoginItemOffWhenAsked() {
        settings.hasSeenWelcome = true
        loginItem.isEnabled = true
        let model = makeModel()
        #expect(model.launchAtLogin)
        model.launchAtLogin = false
        #expect(model.finish())
        #expect(!loginItem.isEnabled)
    }
}

/// A login item that records changes and can be made to fail.
@MainActor
private final class FakeLoginItem: LoginItemControlling {
    struct Failure: LocalizedError {
        var errorDescription: String? { "Registration failed." }
    }

    var isEnabled = false
    var error: Failure?
    private(set) var changes: [Bool] = []

    func setEnabled(_ isOn: Bool) throws {
        changes.append(isOn)
        if let error { throw error }
        isEnabled = isOn
    }
}

/// An available feature showing the given items, all on by default, each with its own symbol.
@MainActor
private final class WelcomeItemsFeature: Feature {
    static let id: FeatureID = "welcomeItems"
    static let displayName: LocalizedStringResource = "Items"
    static let symbolName = "circle"

    let isAvailable = true
    private let itemIDs: [String]

    init(itemIDs: [String]) {
        self.itemIDs = itemIDs
    }

    var menuBarItems: [MenuBarItem] {
        itemIDs.map { id in
            MenuBarItem(
                id: id, title: "Item", caption: "Item", symbolName: "symbol.\(id)", tint: .gray,
                defaultEnabled: true,
                reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        }
    }

    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}

/// The Sensors module on a Mac without a sensor or a fan.
@MainActor
private final class MissingSensorsFeature: Feature {
    static let id: FeatureID = "sensors"
    static let displayName: LocalizedStringResource = "Sensors"
    static let symbolName = "circle"
    static let tint = Color.orange

    let isAvailable = false
    let menuBarItems: [MenuBarItem] = []
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
