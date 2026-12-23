import AppKit
import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins that the menu bar's labels share one memory of which items are past their limit
/// (`StatusBarController.warnings`), and that it covers only the items shown.
@MainActor
@Suite(.serialized)
final class SharedWarningTests {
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

    private nonisolated static let suiteName = "test.gauge.SharedWarningTests"

    private func controller(_ feature: LevelFeature) -> StatusBarController {
        StatusBarController(
            features: [feature], settings: settings, sampler: Sampler(), activator: CombinedQuietActivator())
    }

    @Test func aShownLabelRecordsItsReadingAndHoldsTheWarning() async {
        let feature = LevelFeature(value: 0.95)
        let controller = controller(feature)
        controller.reload()
        #expect(await settles { controller.warnings.isPast(0.9, itemID: LevelFeature.itemID) })
        feature.level.value = 0.88
        try? await Task.sleep(for: .milliseconds(200))
        #expect(controller.warnings.isPast(0.9, itemID: LevelFeature.itemID))
        feature.level.value = 0.8
        #expect(await settles { !controller.warnings.isPast(0.9, itemID: LevelFeature.itemID) })
    }

    /// A reading only the Combined item shows is remembered just the same.
    @Test func theCombinedItemUsesTheSameMemory() async {
        settings.setEnabled(false, itemID: LevelFeature.itemID)
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: LevelFeature.itemID, style: .value)]
        let feature = LevelFeature(value: 0.95)
        let controller = controller(feature)
        controller.reload()
        #expect(await settles { controller.warnings.isPast(0.9, itemID: LevelFeature.itemID) })
        controller.reload()
        #expect(controller.warnings.isPast(0.9, itemID: LevelFeature.itemID))
    }

    /// Shown again hours later, an item is judged on what it reads then.
    @Test func anItemNoLongerShownIsForgotten() async {
        let controller = controller(LevelFeature(value: 0.95))
        controller.reload()
        #expect(await settles { controller.warnings.isPast(0.9, itemID: LevelFeature.itemID) })
        settings.setEnabled(false, itemID: LevelFeature.itemID)
        controller.reload()
        #expect(!controller.warnings.isPast(0.9, itemID: LevelFeature.itemID))
    }
}
