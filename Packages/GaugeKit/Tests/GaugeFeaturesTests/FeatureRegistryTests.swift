import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeFeatures
@testable import GaugeUI

@Suite @MainActor struct FeatureRegistryTests {
    /// With a limit the switch says on which side of it the reading turns red; a title of the item's own
    /// would never be read, and `LimitRow` asserts that there is none.
    @Test func onlyAWarningWithoutALimitHasATitleOfItsOwn() {
        let titled = FeatureRegistry.makeAll().flatMap(\.menuBarItems).filter { $0.warningSwitchTitle != nil }
        #expect(!titled.isEmpty)
        #expect(titled.allSatisfy { $0.warningRule?.hasAdjustableThreshold == false })
    }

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

    @Test func registryOrderPutsTheGPUAfterTheCPU() {
        #expect(
            FeatureRegistry.makeAll().map(\.featureID.rawValue) == [
                "cpu", "gpu", "memory", "sensors", "network", "disk", "battery", "bluetooth", "sound", "keepAwake",
                "clock",
            ])
    }

    @Test func featureIDsAreUnique() {
        let ids = FeatureRegistry.makeAll().map(\.featureID)
        #expect(Set(ids).count == ids.count)
    }

    /// A new module's icon must not be the only thin one in the menu bar.
    @Test func everyIconInTheMenuBarIsSolid() {
        for item in FeatureRegistry.makeAll().flatMap(\.menuBarItems) {
            let reading = item.reading()
            let isShown =
                item.supportedStyles.contains(.histogram)
                || item.supportedStyles.contains(.value) && reading.activity == nil && reading.valueLayout != .textOnly
                    && reading.pair?.hasSymbols != true
            let name = reading.symbolName ?? item.symbolName
            guard isShown, name.hasPrefix("gauge.") else { continue }
            #expect(MenuBarIcon.named(name, level: 0.5) != nil, "\(item.id): \(name)")
        }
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

    /// What each module's Settings page says under its name, and its colour.
    @Test func everyFeatureHasASummaryAndAColour() {
        let expected: [FeatureID: (summary: String, tint: Color)] = [
            "cpu": ("Processor load, cores and the busiest processes.", .blue),
            "gpu": ("How busy the graphics processor is.", .purple),
            "memory": ("Memory use, pressure and the busiest processes.", .green),
            "sensors": ("Temperatures, fan speeds and when they turn red.", .orange),
            "network": ("Upload and download speeds.", .indigo),
            "disk": ("Startup disk space and mounted volumes.", .gray),
            "battery": ("Charge level, health and time remaining.", .green),
            "bluetooth": ("Bluetooth device batteries.", .blue),
            "sound": ("Output devices, microphones and the volume of each app.", .pink),
            "clock": ("The time, a calendar and world clocks.", .red),
            "keepAwake": ("Keeps the Mac awake for a while, or until you turn it off.", .brown),
        ]
        for feature in FeatureRegistry.makeAll() {
            let module = type(of: feature)
            #expect(String(localized: module.summary) == expected[feature.featureID]?.summary)
            #expect(module.tint == expected[feature.featureID]?.tint, "\(feature.featureID)")
        }
    }

    /// The coloured tiles in Settings read as one set, also where a tile stands for a menu bar item: the menu bar
    /// has some of these symbols filled.
    @Test func everyTileHasAnOutlinedSymbol() {
        let features = FeatureRegistry.makeAll()
        let symbols = Set(features.flatMap { [type(of: $0).symbolName] + $0.menuBarItems.map(\.symbolName) })
        #expect(symbols.isSuperset(of: ["speaker.wave.2.fill", "mic.fill", "cup.and.saucer.fill"]), "\(symbols)")
        for symbol in symbols {
            let outline = SidebarIcon.outline(of: symbol)
            #expect(!outline.hasSuffix(".fill"))
            #expect(
                GaugeIcon.isGaugeIcon(outline)
                    || NSImage(systemSymbolName: outline, accessibilityDescription: nil) != nil, "\(outline)")
        }
    }

    /// The main items have their module's colour, so Settings reads as one set.
    @Test func theMainItemsHaveTheirModulesColour() {
        let tints = Dictionary(
            uniqueKeysWithValues: FeatureRegistry.makeAll().flatMap { feature in
                feature.menuBarItems.map { ($0.id, (item: $0.tint, module: type(of: feature).tint)) }
            })
        for id in ["cpu", "memory", "network", "disk"] {
            #expect(tints[id] != nil, "\(id) is missing")
        }
        // The last four are absent on a Mac without the hardware.
        for id in ["cpu", "memory", "network", "disk", "cpu.gpu", "temperature", "fans", "battery"] {
            guard let tint = tints[id] else { continue }
            #expect(tint.item == tint.module, "\(id)")
        }
    }

    /// An item presented under one that isn't listed itself would be nowhere in Settings.
    @Test func itemsArePresentedUnderAListedItemOfTheirFeature() {
        for feature in FeatureRegistry.makeAll() {
            let listed = StyleChoices.listed(feature.menuBarItems).map(\.id)
            for item in feature.menuBarItems {
                guard let parent = item.presentedUnder else { continue }
                #expect(listed.contains(parent), "\(item.id) is under \(parent)")
            }
        }
    }

    @Test func styleGridsNameTheStylesTheirItemsDraw() {
        let items = FeatureRegistry.makeAll().flatMap(\.menuBarItems)
        func names(_ id: String) -> [String] {
            guard let item = items.first(where: { $0.id == id }) else { return [] }
            return StyleChoices.choices(for: item, among: items).map { "\($0.id) \(String(localized: $0.name))" }
        }
        #expect(
            names("memory") == [
                "memory:value Symbol & Value", "memory:labelValue Label & Value", "memory:graph Graph",
                "memory:ring Ring", "memory:bar Bar", "memory:histogram Histogram", "memory.pages:value Activity Dots",
                "memory.usedFree:value Stack", "memory.usedFree:bar Two Bars",
            ])
        #expect(names("disk.activity") == ["disk.activity:value Speed", "disk.activityDots:value Activity Dots"])
        #expect(
            names("network") == [
                "network:value Speed", "network:graph Graph", "network:ring Ring", "network:bar Bar",
                "network:histogram Histogram",
            ])
        #expect(names("network.vpn") == ["network.vpn:value Symbol"])
        #expect(names("network.country") == ["network.country:value Flag"])
        #expect(names("sound.mic") == ["sound.mic:value Symbol"])
    }

    /// Text and Stack are for items made for them: the clock's.
    @Test func onlyTheClockOffersTextOrStack() {
        for feature in FeatureRegistry.makeAll() where feature.featureID != "clock" {
            for item in feature.menuBarItems {
                #expect(!item.supportedStyles.contains(.text) && !item.supportedStyles.contains(.stack), "\(item.id)")
            }
        }
    }

    /// Every feature can be set up in Settings: it lists its items, or, like Bluetooth before
    /// any device is known, has a section of its own.
    @Test func everyFeatureHasItemsWithStylesOrAPage() {
        for feature in FeatureRegistry.makeAll() {
            #expect(
                !feature.menuBarItems.isEmpty || feature.settingsSections(in: .menuBar) != nil || !feature.isAvailable,
                "\(feature.featureID) has no menu bar items and no Settings page")
            for item in feature.menuBarItems {
                #expect(!item.supportedStyles.isEmpty, "\(item.id) has no styles")
            }
        }
    }
}
