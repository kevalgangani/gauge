import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import ClockFeature
@testable import GaugeFeatures

/// The dropdowns in the README and on the website, with made-up readings. See scripts/draw-docs-pictures.py.
@Suite(.serialized) @MainActor struct DocsDropdowns {
    private func write(_ dropdown: some View, _ name: String, command: DropdownMenuItem?, _ modules: MadeUpModules)
        throws
    {
        let related = RelatedModulesAction { id in
            let feature = modules[id]
            return feature.relatedValue.map {
                RelatedSummary(
                    title: type(of: feature).displayName, symbolName: type(of: feature).symbolName, value: $0)
            }
        } open: { _ in
        }
        let view =
            dropdown
            .environment(\.dropdownCommand, command)
            .environment(\.openModuleSettings) {}
            .environment(\.dropdownVisibleHeight, 3_000)
            .environment(\.relatedModules, related)
            .background(Color(nsColor: .windowBackgroundColor))
        for isDark in [false, true] {
            let picture = ViewRenderer.image(of: view, width: 320, isDark: isDark)
            try ViewRenderer.save(
                PictureFrame.framed(picture, corners: 13, isDark: isDark), named: name, isDark: isDark)
        }
    }

    @Test func dropdowns() async throws {
        let modules = await MadeUpModules(.fine, samples: 300)
        for id in ["cpu", "gpu", "memory", "disk", "sensors", "network", "battery", "bluetooth", "keepAwake"] {
            let feature = modules[FeatureID(rawValue: id)]
            try write(feature.detailView, "dropdown-\(id)", command: feature.menuItems.first, modules)
        }

        let shown: [FeatureID] = ["cpu", "memory", "network", "battery"]
        let combined = DropdownContainer(maxHeight: 3_000) {
            DropdownHeader(title: "Combined")
        } content: {
            ForEach(shown, id: \.self) { CombinedBlock(modules[$0]) {} }
        }
        .environment(\.disclosureSelection, DisclosureSelection(openID: CombinedBlock.id(of: "cpu")))
        try write(combined, "dropdown-combined", command: nil, modules)
        try write(clock().detailView, "dropdown-clock", command: nil, modules)
    }

    /// 9:41 on a Wednesday morning in California.
    private func clock() -> ClockMonitor {
        let defaults = TestDefaults(["clock.cities": ["America/New_York", "Europe/London", "Asia/Tokyo"]]).defaults
        let place = ClockPlace(
            timeZone: TimeZone(identifier: "America/Los_Angeles") ?? .gmt, calendar: Calendar(identifier: .gregorian),
            locale: Locale(identifier: "en_US"))
        let clock = ClockMonitor(
            preferences: ClockPreferences(defaults: defaults), ticker: ClockTicker(), place: place,
            settings: SettingsStore(defaults: defaults))
        clock.model.tickedAt = Date(timeIntervalSince1970: 1_798_047_684)
        return clock
    }
}
