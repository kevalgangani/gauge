import Foundation
import Testing

@testable import GaugeFeatures
@testable import GaugeUI

@Suite @MainActor struct SettingsCommandTests {
    /// "Open Battery Settings" and its like, the button at the left of the title bar.
    @Test func eachCommandLeadsToTheModulesOwnPage() {
        let real = SystemSettingsPage.openURL
        defer { SystemSettingsPage.openURL = real }
        var opened: [URL] = []
        SystemSettingsPage.openURL = {
            opened.append($0)
            return true
        }
        let pages: [(module: String, page: SystemSettingsPage)] = [
            ("network", .network), ("battery", .battery), ("bluetooth", .bluetooth), ("sound", .sound),
        ]
        for feature in FeatureRegistry.makeAll()
        where pages.contains(where: { $0.module == feature.featureID.rawValue }) {
            feature.menuItems.first?.action()
        }
        #expect(opened == pages.map(\.page.url))
    }
}
