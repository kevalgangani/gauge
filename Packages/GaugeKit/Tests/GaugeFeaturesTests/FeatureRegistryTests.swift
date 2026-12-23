import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import GaugeFeatures

@Suite @MainActor struct FeatureRegistryTests {
    /// Features read their settings as they are made, so 1.7.0's must be carried over by then.
    @Test func theSettingsAreMigratedBeforeTheFeaturesAreMade() {
        let store = TestDefaults()
        defer { store.cleanUp() }
        var versionWhenMade = 0
        _ = FeatureRegistry.makeAll(migrating: store.defaults) {
            versionWhenMade = store.defaults.integer(forKey: "settings.version")
            return []
        }
        #expect(versionWhenMade == SettingsMigration.current)
    }

    @Test func registersTheCPUFeature() {
        #expect(FeatureRegistry.makeAll().map(\.featureID).contains("cpu"))
    }

    @Test func registryOrderIsCPUMemorySensorsNetworkDiskBatterySoundKeepAwake() {
        #expect(
            FeatureRegistry.makeAll().map(\.featureID.rawValue) == [
                "cpu", "memory", "sensors", "network", "disk", "battery", "sound", "keepAwake",
            ])
    }

    @Test func featureIDsAreUnique() {
        let ids = FeatureRegistry.makeAll().map(\.featureID)
        #expect(Set(ids).count == ids.count)
    }

    /// Item ids become settings keys and autosave names, so they must be unique app-wide.
    @Test func menuBarItemIDsAreUniqueAcrossAllFeatures() {
        let ids = FeatureRegistry.makeAll().flatMap(\.menuBarItems).map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    /// A rule with a limit to hover around needs a margin, or its warning flickers. The margin
    /// must leave room to come back inside from any limit the user can pick.
    @Test func everyAdjustableWarningRuleHasASensibleMargin() {
        for item in FeatureRegistry.makeAll().flatMap(\.menuBarItems) {
            guard let rule = item.warningRule else { continue }
            guard rule.hasAdjustableThreshold else {
                #expect(rule.margin == 0, "\(item.id)")
                // With no limit to name, its alert says what is wrong.
                #expect(item.alertReason != nil, "\(item.id)")
                continue
            }
            #expect(rule.margin > 0, "\(item.id)")
            #expect(rule.margin < rule.range.upperBound - rule.range.lowerBound, "\(item.id)")
            if rule.comparison == .above { #expect(rule.range.lowerBound - rule.margin > 0, "\(item.id)") }
        }
    }

    /// Every feature can be set up in Settings: it lists its items, or, like Battery on a Mac
    /// without a battery before any Bluetooth device is chosen, has a page of its own.
    @Test func everyFeatureHasItemsWithStylesOrAPage() {
        for feature in FeatureRegistry.makeAll() {
            #expect(
                !feature.menuBarItems.isEmpty || feature.settingsPage != nil,
                "\(feature.featureID) has no menu bar items and no Settings page")
            for item in feature.menuBarItems {
                #expect(!item.supportedStyles.isEmpty, "\(item.id) has no styles")
            }
        }
    }
}
