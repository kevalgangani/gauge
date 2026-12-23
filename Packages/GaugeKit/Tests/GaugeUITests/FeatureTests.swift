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
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    private(set) var openings = 0
    func detailDidOpen() { openings += 1 }
    func detailDidClose() { openings -= 1 }
}

/// A feature with one history chart and settings rows, and no per-item overrides.
@MainActor private final class ChartStubFeature: Feature {
    static let id: FeatureID = "chartStub"
    static let displayName: LocalizedStringResource = "Chart Stub"
    static let symbolName = "questionmark"
    var isAvailable: Bool { true }
    var menuBarItems: [MenuBarItem] { [] }
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { AnyView(EmptyView()) }
    var historyCharts: [HistoryChartSpec] {
        let line = HistoryLine(seriesKey: "chartStub.only", label: "Line", color: .blue)
        return [HistoryChartSpec(id: "only", title: "Only", layout: .lines([line]), scale: .peak(floor: 1)) { "\($0)" }]
    }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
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

    /// A feature that doesn't tell its items apart gives every item its own dropdown,
    /// history charts and settings rows.
    @Test func perItemDropdownDefaultsToTheFeaturesOwn() {
        let feature: any Feature = ChartStubFeature()
        #expect(feature.historyCharts(for: "anyItem").map(\.id) == ["only"])
        #expect(feature.settingsView(for: "anyItem") != nil)
        let plain: any Feature = StubFeature()
        #expect(plain.historyCharts(for: "anyItem").isEmpty)
        #expect(plain.settingsView(for: "anyItem") == nil)
        _ = plain.detailView(for: "anyItem")
    }
}
