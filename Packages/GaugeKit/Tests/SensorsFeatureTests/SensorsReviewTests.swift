import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import SensorsFeature

extension SensorsDropdownTests {
    private func elements(_ view: some View) async throws -> [AccessibilityElement] {
        try await HostedView(view).elements()
    }

    private func overview(_ monitor: SensorsMonitor, fanCount: Int = 2) -> [String] {
        SensorsOverview.rows(
            model: monitor.model, preferences: monitor.preferences, unit: .celsius, fanCount: fanCount,
            namesFastestFan: false
        ).map { String(localized: $0.label) }
    }

    /// One good read and three failed ones: nothing old stands there as current.
    @Test func afterFailedReadsThereAreOnlyDashes() async throws {
        defer { store.cleanUp() }
        let good = snapshot(sensors: boardSensors, fans: boardFans, at: 0)
        let failure = Result<SensorSnapshot, any Error>.failure(ReadFailure())
        let monitor = await monitor(results: [.success(good), failure, failure, failure])
        for _ in 0..<3 { await monitor.model.sample() }
        #expect(monitor.model.displayedGroups.isEmpty && monitor.model.displayedFans.isEmpty)
        let said = try await said(monitor.detailView)
        #expect(!said.contains("°C") && !said.contains(" rpm"), "\(said)")
        let chart = SensorsDropdown.temperatureChart(sensors: boardSensors, hidden: [], unit: { .celsius })
        let lines = SensorsDropdown.temperatureLines(chart, model: monitor.model, unit: .celsius)
        #expect(lines.map(\.samples) == [[62], [58], [52]], "each line keeps its own history")
        #expect(lines.map(\.text) == ["—", "—", "—"])
    }

    /// Most Macs have this row: sensors of no group.
    @Test func theRowOfUnlistedSensorsSaysNoValue() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor(boardSensors + [sensor("PMU tcal", .other, 40)])
        let closed = try await elements(monitor.detailView.environment(\.disclosureSelection, DisclosureSelection()))
        let said = closed.map(\.spoken)
        #expect(said.contains("1 more sensor, Collapsed"), "\(said)")
    }

    @Test func withEveryGroupHiddenTheyAreNotCalledMore() async throws {
        defer { store.cleanUp() }
        let hidden = SensorCategory.groupedCases.map(\.rawValue)
        let said = try await said(await monitor(saved: ["sensors.hiddenGroups": hidden]).detailView)
        #expect(said.contains("6 sensors") && !said.contains("more sensors"), "\(said)")
    }

    @Test func withoutATemperatureSensorTheSectionSaysSo() async throws {
        defer { store.cleanUp() }
        let view = SensorTemperatures(sensors: [], hidden: [], unit: .celsius, loadState: .ready)
        let said = try await said(view)
        #expect(said.contains("No data"), "\(said)")
    }

    /// An unknown sensor keeps its long raw name; cut off before its number, rows would read alike.
    @Test(arguments: [("PMU tcal", 2), ("PMU tdie temperature sensor", 1)])
    func longNamesTakeOneColumn(name: String, columns: Int) async throws {
        defer { store.cleanUp() }
        let others = (1...4).map { sensor("\(name) \($0)", .other, 40) }
        let monitor = await monitor(others)
        let selection = DisclosureSelection(openID: "sensors.unlisted")
        let view = HostedView(monitor.detailView.environment(\.disclosureSelection, selection))
        try await view.resizeToFit()
        let rows = try await view.elements()
            .filter { $0.spoken.hasPrefix(name) }
        #expect(rows.count == 4, "\(rows.map(\.spoken))")
        #expect(Set(rows.map { $0.frame.minX.rounded() }).count == columns, "\(rows.map(\.frame))")
    }

    /// The overview keeps its height: a third row whatever the state, and two without fans.
    @Test func theThirdRowIsTheAverageOfTheGPUOrElseTheCPU() async {
        defer { store.cleanUp() }
        #expect(overview(await monitor()) == ["Hottest sensor", "Fastest fan", "GPU average"])
        let cpuOnly = [sensor("CPU Die 1", .cpu, 62)]
        #expect(overview(await monitor(cpuOnly)) == ["Hottest sensor", "Fastest fan", "CPU average"])
        #expect(overview(await monitor(sampled: false)).count == 3)
        #expect(overview(await monitor(results: [.failure(ReadFailure())])).count == 3)
        #expect(overview(await monitor(saved: ["sensors.hiddenGroups": ["gpu"]])).last == "CPU average")
    }

    @Test func aMacWithoutFansHasNoFanSectionsAndTwoRows() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor(fans: [], fanCount: 0)
        #expect(overviewIDs(monitor, fanCount: 0) == ["hottest", "average"])
        let said = try await said(monitor.detailView)
        #expect(!said.contains("Fan history") && !said.contains("rpm"), "\(said)")
    }

    /// A fan at its lowest speed must not fill the graph.
    @Test func theFanGraphHasTheMenuBarItemsScale() async {
        defer { store.cleanUp() }
        let monitor = await monitor()
        #expect(monitor.historyCharts.last?.scale == .fixed(0...5_777))
        #expect(SensorsDropdown.fansChart(count: 2, fans: []).scale == .peak(floor: 1_000))
    }

    @Test func theRingIsSaidWithItsUnit() async throws {
        defer { store.cleanUp() }
        let said = try await elements(await monitor().detailView).map(\.spoken)
        #expect(said.contains("Hottest temperature, 62°C"), "\(said)")
    }

    @Test func theRingHasTheChosenColour() async throws {
        defer { store.cleanUp() }
        let red = RGBAColor(red: 1, green: 0, blue: 0)
        SettingsStore(defaults: store.defaults).setDropdownColor(red, featureID: "sensors", wellID: "temperature")
        let saved = ["dropdown.sensors.sections": ["graph"], "dropdown.sensors.hidden": ["graph", "fans"]]
        let monitor = await monitor(saved: saved)
        let view = HostedView(monitor.combinedSummary.frame(width: 320))
        let image = try #require(try await view.picture())
        let reds = (0..<image.pixelsWide / 4).reduce(0) { count, x in
            count
                + (0..<image.pixelsHigh).filter { y in
                    guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                    return color.redComponent > 0.9 && color.greenComponent < 0.3 && color.blueComponent < 0.3
                }.count
        }
        #expect(reds > 100, "\(reds)")
    }

    @Test func aHiddenGroupHasNoLineInTheGraph() async throws {
        defer { store.cleanUp() }
        let said = try await said(await monitor(saved: ["sensors.hiddenGroups": ["gpu"]]).detailView)
        #expect(said.contains("CPU, 58") && !said.contains("GPU, 52"), "\(said)")
    }

    @Test func theGroupsStandInTheirOrder() async throws {
        defer { store.cleanUp() }
        let said = try await said(await monitor().detailView)
        let places = try ["CPU, average of 2", "GPU, average of 2", "Memory, 44", "Storage, 35"].map { part in
            try #require(said.range(of: part), "\(part): \(said)").lowerBound
        }
        #expect(places == places.sorted(), "\(said)")
    }

    /// The graph's legend, which says the same, is hidden so that it can't stand in for a row.
    @Test func eachFansRowHasItsOwnSpeed() async throws {
        defer { store.cleanUp() }
        let saved = ["dropdown.sensors.sections": ["fansGraph", "fans"], "dropdown.sensors.hidden": ["fansGraph"]]
        let said = try await elements(await monitor(saved: saved).detailView).map(\.spoken)
        #expect(said.contains("Fan 1, 1,860 rpm") && said.contains("Fan 2, 1,994 rpm"), "\(said)")
    }

    @Test func combinedsValueFollowsTheUnit() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor(unit: { .fahrenheit })
        var headline: DropdownHeadline?
        let view = HostedView(
            monitor.combinedSummary.onPreferenceChange(DropdownHeadlineKey.self) { value in
                MainActor.assumeIsolated { headline = value }
            })
        _ = try await view.elements()
        #expect(headline?.parts.map(\.text) == ["144°F"])
    }

    /// A Mac with fans and no temperature sensor has no temperature history to open in Combined.
    @Test func withoutTemperaturesCombinedHasNothingToOpen() async {
        defer { store.cleanUp() }
        #expect(await monitor().combinedDetail != nil)
        let reader = FakeSensorReader(inventory: SensorInventory(hasTemperatures: false, fanCount: 1))
        let fansOnly = SensorsMonitor(
            reader: reader, preferences: SensorsPreferences(defaults: store.defaults),
            temperatureUnit: { .celsius }, settings: SettingsStore(defaults: store.defaults))
        #expect(fansOnly.combinedDetail == nil)
    }
}
