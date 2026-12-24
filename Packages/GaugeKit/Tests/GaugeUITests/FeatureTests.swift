import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@MainActor private final class StubFeature: Feature {
    static let id: FeatureID = "stub"
    static let displayName: LocalizedStringResource = "Stub"
    static let symbolName = "questionmark"
    var isAvailable: Bool { true }
    var menuBarItems: [MenuBarItem] { [] }
    var detailView: AnyView { AnyView(EmptyView()) }
    func start(sampler: Sampler) {}
    func stop() {}
    private(set) var openings = 0
    func detailDidOpen() { openings += 1 }
    func detailDidClose() { openings -= 1 }
}

@Suite @MainActor struct FeatureTests {
    /// A feature that doesn't tell its overview from the rest reads for both.
    @Test func aSummaryIsAnOpenDetailUnlessTheFeatureKnowsBetter() {
        let stub = StubFeature()
        let feature: any Feature = stub
        feature.summaryDidOpen()
        #expect(stub.openings == 1)
        feature.detailDidOpen()
        feature.detailDidClose()
        #expect(stub.openings == 1)
        feature.summaryDidClose()
        #expect(stub.openings == 0)
    }

    @Test func featureIDIsTheTypeIDFromAnExistential() {
        let feature: any Feature = StubFeature()
        #expect(feature.featureID == "stub")
    }

    @Test func menuItemsDefaultToNone() {
        let feature: any Feature = StubFeature()
        #expect(feature.menuItems.isEmpty)
    }

    @Test func historyChartsDefaultToNone() {
        let feature: any Feature = StubFeature()
        #expect(feature.historyCharts.isEmpty)
    }

    @Test func aFeatureSaysNothingOfItselfUnlessItWantsTo() {
        let feature: any Feature = StubFeature()
        #expect(type(of: feature).tint == .gray)
        #expect(String(localized: type(of: feature).summary).isEmpty)
        #expect(SettingsTab.allCases.allSatisfy { feature.settingsSections(in: $0) == nil })
        #expect(feature.relatedModules.isEmpty && feature.relatedValue == nil)
    }

    @Test func settingsTabsAreInTheOrderShown() {
        #expect(SettingsTab.allCases.map(\.id) == ["menuBar", "dropdown", "alerts", "options"])
    }

    /// Without the app, as in previews, a dropdown knows no other module.
    @Test func aDropdownKnowsNoOtherModuleUntilTheAppSaysSo() {
        var environment = EnvironmentValues()
        #expect(environment.relatedModules.summary("gpu") == nil)
        environment.relatedModules.open("gpu")

        var opened: [FeatureID] = []
        environment.relatedModules = RelatedModulesAction(
            summary: { RelatedSummary(title: "GPU", symbolName: "gauge.gpu", value: $0 == "gpu" ? "17%" : nil) },
            open: { opened.append($0) })
        #expect(environment.relatedModules.summary("gpu")?.value == "17%")
        environment.relatedModules.open("gpu")
        #expect(opened == ["gpu"])
    }
}
