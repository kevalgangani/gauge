import AppKit
import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import SensorsFeature

/// Pins the per-item dropdowns: the Temperature item opens the temperatures and shows the
/// Temperature history; the Fans item opens the fans and shows the Fans history.
@Suite @MainActor final class SensorsItemDropdownTests {

    private let locale = Locale(identifier: "en_US")

    private func makeMonitor(fanCount: Int = 2, _ test: String = #function) throws -> SensorsMonitor {
        let (defaults, _) = try testDefaults(test)
        let reader = FakeSensorReader(inventory: SensorInventory(hasTemperatures: true, fanCount: fanCount))
        return SensorsMonitor(
            reader: reader, preferences: SensorsPreferences(defaults: defaults), temperatureUnit: { .celsius })
    }

    @Test func eachItemOpensItsOwnDropdown() {
        #expect(SensorsMonitor.dropdown(for: "temperature") == .temperature)
        #expect(SensorsMonitor.dropdown(for: "fans") == .fans)
        // An unknown id falls back to the temperatures, the feature's own dropdown.
        #expect(SensorsMonitor.dropdown(for: "unknown") == .temperature)
    }

    @Test func eachItemShowsOnlyItsOwnHistoryChart() throws {
        let monitor = try makeMonitor()
        #expect(monitor.historyCharts(for: "temperature").map(\.id) == ["temperature"])
        #expect(monitor.historyCharts(for: "fans").map(\.id) == ["fans"])
        let fans = try #require(monitor.historyCharts(for: "fans").first)
        // The recorded keys stay the same, so history taken before the split still shows.
        #expect(fans.seriesKeys == ["fans.0", "fans.1"])
        // The feature-wide list still has both, for anything that wants every chart.
        #expect(monitor.historyCharts.map(\.id) == ["temperature", "fans"])
    }

    @Test func fanlessMacHasNoFansDropdownOrChart() throws {
        let monitor = try makeMonitor(fanCount: 0)
        #expect(monitor.menuBarItems.map(\.id) == ["temperature"])
        #expect(monitor.historyCharts(for: "temperature").map(\.id) == ["temperature"])
        #expect(monitor.historyCharts(for: "fans").isEmpty)
    }

    @Test func onlyTheTemperatureItemHasDropdownSettings() throws {
        let monitor = try makeMonitor()
        #expect(monitor.settingsView(for: "temperature") != nil)
        #expect(monitor.settingsView(for: "fans") == nil)
    }

    @Test func bothDropdownsRender() throws {
        let monitor = try makeMonitor()
        #expect(ImageRenderer(content: monitor.detailView(for: "temperature")).nsImage != nil)
        #expect(ImageRenderer(content: monitor.detailView(for: "fans")).nsImage != nil)
    }

    @Test func defaultSectionsAreTodaysTilesInTodaysOrder() {
        #expect(SensorsDropdown.sections.map(\.id) == ["graph", "temperatures", "fansGraph", "fans", "apps"])
        let order = SensorsDropdown.sections.map(\.id)
        #expect(SensorsDetailView.visibleTiles(hasApps: true, order: order) == [.history, .temperatures, .apps])
        #expect(SensorsDetailView.visibleTiles(hasApps: false, order: order) == SensorsDetailView.tiles)
        #expect(SensorsFansDetailView.visibleTiles(hasApps: true, order: order) == [.history, .fans, .apps])
        #expect(SensorsFansDetailView.visibleTiles(hasApps: false, order: order) == SensorsFansDetailView.tiles)
    }

    @Test func hiddenSectionsAreLeftOutAndOrderIsKept() {
        let order = ["apps", "temperatures", "fans"]
        #expect(SensorsDetailView.visibleTiles(hasApps: true, order: order) == [.apps, .temperatures])
        #expect(SensorsFansDetailView.visibleTiles(hasApps: false, order: order) == [.fans])
    }

    @Test func temperatureDropdownHasNoFansTile() {
        #expect(SensorsDetailView.tiles == [.history, .temperatures])
    }

    @Test func fansDropdownShowsTheGraphThenTheFans() {
        #expect(SensorsFansDetailView.tiles == [.history, .fans])
    }

    @Test func fansHeaderNamesTheFastestFan() async throws {
        let model = SensorsModel(
            reader: FakeSensorReader([.success(snapshot(fans: [fan(0, rpm: 1_345), fan(1, rpm: 1_505)], at: 0))]))
        await model.sample()
        let view = SensorsFansDetailView(model: model)
        #expect(SensorsFansDetailView.context(fastest: model.displayedFastestFan) == "Fastest: Fan 2")
        #expect(SensorsFansDetailView.context(fastest: nil) == nil)
        #expect(SensorsFansDetailView.headerParts(fastest: model.displayedFastestFan, locale: locale)?.value == "1,505")
        #expect(SensorsFansDetailView.headerParts(fastest: model.displayedFastestFan, locale: locale)?.unit == "rpm")
        #expect(SensorsFansDetailView.headerParts(fastest: nil, locale: locale) == nil)
        #expect(!view.isLoading)
        #expect(view.legendValue(for: 0, locale: locale) == "1,345")
        #expect(view.legendValue(for: 1, locale: locale) == "1,505")
    }

    @Test func fansHeaderLoadsThenShowsADashWhenUnavailable() async throws {
        let loading = SensorsFansDetailView(model: SensorsModel(reader: FakeSensorReader()))
        #expect(loading.isLoading)
        #expect(loading.legendValue(for: 0, locale: locale) == "")

        let failing = SensorsModel(reader: FakeSensorReader([.failure(ReadFailure())]))
        await failing.sample()
        let unavailable = SensorsFansDetailView(model: failing)
        #expect(!unavailable.isLoading)
        #expect(unavailable.legendValue(for: 0, locale: locale) == "—")
    }

    @Test func fansGraphDrawsOneLinePerFanInTheFanColours() async throws {
        let model = SensorsModel(
            reader: FakeSensorReader([
                .success(snapshot(fans: [fan(0, rpm: 1_200), fan(1, rpm: 2_000)], at: 0)),
                .success(snapshot(fans: [fan(0, rpm: 1_300), fan(1, rpm: 2_100)], at: 1)),
            ]))
        await model.sample()
        await model.sample()
        let series = SensorsFansDetailView.series(model)
        #expect(series.map(\.id) == ["fan0", "fan1"])
        #expect(series.map(\.values) == [[1_200, 1_300], [2_000, 2_100]])
        #expect(series.map(\.color) == [GaugeColor.fans[0], GaugeColor.fans[1]])
    }

    @Test func temperatureDropdownIsTitledTemperature() {
        #expect(String(localized: SensorsDetailView.title) == "Temperature")
    }

    /// The fan graph spans 0 to the highest recent speed plus 15% headroom, never below the
    /// history chart's 1,000 rpm floor, so normal changes around 1,400 rpm show.
    @Test func fanGraphScalesToTheRecentPeak() {
        #expect(SensorsFansDetailView.graphRange(series: [[1_345, 1_400], [1_505, 1_480]]) == 0...(1_505 * 1.15))
        #expect(SensorsFansDetailView.graphRange(series: [[500, 600]]) == 0...1_000)
        #expect(SensorsFansDetailView.graphRange(series: []) == 0...1_000)
        #expect(SensorsFansDetailView.graphRange(series: [[.nan, .infinity, 2_000]]) == 0...(2_000 * 1.15))
        #expect(SensorsMonitor.fanScaleFloor == 1_000)
        // The menu bar keeps its 0-to-maximum-speed range.
        #expect(SensorsMonitor.fanGraphRange([fan(0, rpm: 1_400)]) == 0...5_777)
    }

    @Test func fanLegendUsesTheSharedPlaceholder() async {
        let failing = SensorsModel(reader: FakeSensorReader([.failure(ReadFailure())]))
        await failing.sample()
        #expect(SensorsFansDetailView(model: failing).legendValue(for: 0) == SensorFormat.placeholder)
    }
}
