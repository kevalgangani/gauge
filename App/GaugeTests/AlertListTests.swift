import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// What Alerts lists follows Settings at once: nothing samples while monitoring is paused.
@MainActor
@Suite(.serialized)
struct AlertListTests {
    @Test func aReadingAddedToCombinedReachesAlertsWhilePaused() throws {
        let settings = SettingsStore(defaults: TestDefaults().defaults)
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "other", style: .value)]
        let features: [any Feature] = [ShownOnlyFeature(settings: settings)]
        let sampler = Sampler(interval: .seconds(60))
        let controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, activator: CombinedQuietActivator())
        let model = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        controller.pause.toggle()
        #expect(model.entry(id: "shown.only")?.item.warningRule == nil)

        model.combined.add(try #require(model.entry(id: "shown.only")).item)
        #expect(model.entry(id: "shown.only")?.item.warningRule != nil)
    }

    /// The migration found only readings 1.7.0 didn't show, so Combined drew nothing.
    @Test func aCombinedLeftWithoutReadingsIsGivenNoneUntilTurnedOnByHand() {
        let settings = SettingsStore(defaults: TestDefaults().defaults)
        settings.isCombinedEnabled = true
        settings.keepsNoCombinedReadings = true
        let features: [any Feature] = [ShownOnlyFeature(settings: settings)]
        let combined = CombinedSettingsModel(features: features, settings: settings)
        #expect(settings.combinedEntries.isEmpty)
        combined.setEnabled(false)
        combined.setEnabled(true)
        #expect(!settings.combinedEntries.isEmpty)
    }

    @Test func anItemAddedOrRemovedReachesAlertsWhilePaused() throws {
        let defaults = TestDefaults().defaults
        let settings = SettingsStore(defaults: defaults)
        let features: [any Feature] = [ShownOnlyFeature(settings: settings)]
        let sampler = Sampler(interval: .seconds(60))
        let controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, activator: CombinedQuietActivator())
        let model = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        controller.pause.toggle()
        var hasLimit: Bool { model.entry(id: "shown.only")?.item.warningRule != nil }
        #expect(!hasLimit)

        let module = try #require(model.modules.first)
        let item = try #require(model.entry(id: "shown.only")).item
        let added = try #require(model.addItem(item, in: module))
        #expect(hasLimit)
        model.removeInstance(added)
        #expect(!hasLimit)
    }
}

/// Like a disk other than the startup one: it has a limit only while it is in the menu bar.
@MainActor
private final class ShownOnlyFeature: Feature {
    static let id: FeatureID = "shownOnly"
    static let displayName: LocalizedStringResource = "Shown Only"
    static let symbolName = "circle"
    private let settings: SettingsStore
    let isAvailable = true

    init(settings: SettingsStore) {
        self.settings = settings
    }

    var menuBarItems: [MenuBarItem] {
        let isShown =
            settings.isEnabled(itemID: "shown.only", default: false)
            || settings.combinedEntries.contains { $0.templateID == "shown.only" }
        let limit = WarningRule(
            comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: false)
        let item =
            MenuBarItem(
                id: "shown.only", title: "Disk", caption: "Disk", symbolName: "circle", tint: .gray,
                defaultEnabled: false,
                warningRule: isShown ? limit : nil,
                reading: { MenuBarReading(valueText: "1", fraction: nil, warningValue: nil) })
        return [item]
    }
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
