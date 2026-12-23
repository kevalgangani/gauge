import GaugeFeatures
import GaugeUI
import Testing

@Suite @MainActor struct FeatureRegistryTests {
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
