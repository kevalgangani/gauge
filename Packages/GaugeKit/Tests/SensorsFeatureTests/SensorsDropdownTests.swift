import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing
import os

@testable import SensorsFeature

private func sensor(_ label: String, _ category: SensorCategory, _ celsius: Double) -> Sensor {
    Sensor(id: "hid:\(label)", rawKey: label, source: .hid, label: label, category: category, celsius: celsius)
}

/// Two CPU and two GPU sensors and one each of memory and storage, as the board draws them.
private let boardSensors = [
    sensor("CPU Die 1", .cpu, 62), sensor("CPU Die 2", .cpu, 54), sensor("GPU 1", .gpu, 53), sensor("GPU 2", .gpu, 51),
    sensor("Memory 1", .memory, 44), sensor("SSD 1", .storage, 35),
]
private let boardFans = [fan(0, rpm: 1_860), fan(1, rpm: 1_994)]

@Suite(.serialized, .survivesRunLoopStops) @MainActor struct SensorsDropdownTests {
    private let store = TestDefaults()

    private func monitor(
        _ sensors: [Sensor] = boardSensors, fans: [FanReading] = boardFans, fanCount: Int = 2,
        saved: [String: Any] = [:], unit: @escaping @Sendable () -> TemperatureUnit = { .celsius },
        results: [Result<SensorSnapshot, any Error>]? = nil, sampled: Bool = true
    ) async -> SensorsMonitor {
        for (key, value) in saved { store.defaults.set(value, forKey: key) }
        let reader = FakeSensorReader(
            inventory: SensorInventory(hasTemperatures: true, fanCount: fanCount),
            results ?? [.success(snapshot(sensors: sensors, fans: fans, at: 0))])
        let monitor = SensorsMonitor(
            reader: reader, preferences: SensorsPreferences(defaults: store.defaults), temperatureUnit: unit,
            settings: SettingsStore(defaults: store.defaults))
        if sampled { await monitor.model.sample() }
        return monitor
    }

    private func said(_ view: some View) async throws -> String {
        try await HostedView(view).elements().map(\.spoken).joined(separator: "|")
    }

    private func overviewIDs(_ monitor: SensorsMonitor) -> [String] {
        SensorsOverview.rows(
            model: monitor.model, preferences: monitor.preferences, unit: .celsius,
            fanCount: monitor.fanCount, namesFastestFan: false
        ).map(\.id)
    }

    // MARK: - Sections

    @Test func theSectionsAreTheBoardsWithTheOverviewFirst() {
        #expect(
            SensorsDropdown.sections.map(\.id)
                == ["overview", "graph", "fansGraph", "fans", "temperatures", "apps"])
        #expect(
            SensorsDropdown.sections.dropLast().dropFirst().map { String(localized: $0.title) }
                == ["Temperature history", "Fan history", "Fans", "Temperatures"])
        #expect(SensorsDropdown.colorWells.map(\.id) == ["temperature", DropdownColorWell.sectionTitlesID])
    }

    @Test func aSectionIsAbsentWhenItsDataCantExist() {
        #expect(
            SensorsDropdown.present(hasTemperatures: true, fanCount: 2)
                == ["overview", "graph", "fansGraph", "fans", "temperatures"])
        #expect(SensorsDropdown.present(hasTemperatures: true, fanCount: 0) == ["overview", "graph", "temperatures"])
        #expect(SensorsDropdown.present(hasTemperatures: false, fanCount: 1) == ["overview", "fansGraph", "fans"])
    }

    @Test func bothItemsOpenOneDropdown() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        let temperature = try await said(monitor.detailView(for: "temperature"))
        #expect(try await said(monitor.detailView(for: "fans")) == temperature)
        for part in ["Temperature history", "Fan history", "Fans", "Temperatures"] {
            #expect(temperature.contains(part), "\(part): \(temperature)")
        }
        #expect(monitor.historyCharts(for: "fans").map(\.id) == ["temperature", "fans"])
        #expect(monitor.historyCharts(for: "temperature").map(\.id) == ["temperature", "fans"])
    }

    @Test func itShowsWhatTheBoardShows() async throws {
        defer { store.cleanUp() }
        let said = try await said(await monitor().detailView)
        for part in [
            "Hottest temperature, 62°", "Hottest sensor, CPU Die 1", "Fastest fan, 1,994 rpm", "GPU average, 52",
            "1,350 to 5,777 rpm", "Fan 1", "1,860 rpm", "CPU, average of 2", "58", "Memory, 44", "Storage, 35",
        ] {
            #expect(said.contains(part), "\(part): \(said)")
        }
        #expect(!said.contains("Show all"), "\(said)")
    }

    // MARK: - The overview

    @Test func aMacWithoutFansHasNoFanSectionsAndTwoRows() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor(fans: [], fanCount: 0)
        #expect(overviewIDs(monitor) == ["hottest", "gpu"])
        let said = try await said(monitor.detailView)
        #expect(!said.contains("Fan history") && !said.contains("rpm"), "\(said)")
    }

    @Test func theGPURowNeedsAGPUSensorTheUserShows() async {
        defer { store.cleanUp() }
        let cpuOnly = await monitor([sensor("CPU Die 1", .cpu, 62)])
        #expect(overviewIDs(cpuOnly) == ["hottest", "fan"])
        let loading = await monitor(sampled: false)
        #expect(overviewIDs(loading) == ["hottest", "fan", "gpu"], "while loading it keeps its height")
        let hidden = await monitor(saved: ["sensors.hiddenGroups": ["gpu"]])
        #expect(overviewIDs(hidden) == ["hottest", "fan"])
    }

    /// Who hid the Fans section still learns which fan is the fastest, as the old header said.
    @Test func withTheFansHiddenTheOverviewNamesTheFastest() async throws {
        defer { store.cleanUp() }
        let saved = [
            "dropdown.sensors.sections": ["graph", "temperatures", "fansGraph", "fans", "apps"],
            "dropdown.sensors.hidden": ["fans"],
        ]
        let said = try await said(await monitor(saved: saved).detailView)
        #expect(!said.contains("1,350 to 5,777 rpm"), "the key hides Fans: \(said)")
        #expect(said.contains("Fan 2, fastest, 1,994 rpm"), "\(said)")
    }

    // MARK: - Temperatures

    @Test func aGroupWithSeveralSensorsOpensAndListsThem() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        let closed = try await said(monitor.detailView)
        #expect(!closed.contains("CPU Die 2"), "\(closed)")
        let open = try await said(
            monitor.detailView.environment(\.disclosureSelection, DisclosureSelection(openID: "sensors.cpu")))
        #expect(open.contains("CPU Die 2, 54"), "\(open)")
    }

    /// The old list of every sensor showed those of hidden groups too.
    @Test func sensorsOfHiddenGroupsAreStillReachable() async throws {
        defer { store.cleanUp() }
        #expect(SensorTemperatures.unlisted(boardSensors, hidden: []).isEmpty)
        #expect(
            SensorTemperatures.unlisted(boardSensors, hidden: [.gpu, .storage]).map(\.label)
                == ["GPU 1", "GPU 2", "SSD 1"])
        let monitor = await monitor(saved: ["sensors.hiddenGroups": ["gpu", "storage"]])
        let selection = DisclosureSelection(openID: "sensors.unlisted")
        let said = try await said(monitor.detailView.environment(\.disclosureSelection, selection))
        for part in ["3 more sensors", "GPU 1, 53", "SSD 1, 35"] {
            #expect(said.contains(part), "\(part): \(said)")
        }
        #expect(!said.contains("GPU, average of"), "\(said)")
    }

    @Test func everyTemperatureFollowsTheUnit() async throws {
        defer { store.cleanUp() }
        let unit = OSAllocatedUnfairLock(initialState: TemperatureUnit.celsius)
        let monitor = await monitor(unit: { unit.withLock { $0 } })
        unit.withLock { $0 = .fahrenheit }
        let said = try await said(monitor.detailView)
        #expect(said.contains("144°") && said.contains("°F") && !said.contains("°C"), "\(said)")
    }

    // MARK: - States

    @Test func aFanStandingStillReadsZeroAndAFanThatStopsAnsweringADash() async throws {
        defer { store.cleanUp() }
        let said = try await said(await monitor(fans: [fan(0, rpm: 0)]).detailView)
        #expect(said.contains("0 rpm"), "\(said)")
        #expect(said.contains("Fan 2, No data"), "\(said)")
    }

    @Test func withoutDataItSaysSo() async throws {
        defer { store.cleanUp() }
        let said = try await said(await monitor(results: [.failure(ReadFailure())]).detailView)
        #expect(said.contains("Hottest temperature, No data"), "\(said)")
        #expect(said.contains("Hottest sensor, No data"), "\(said)")
    }

    // MARK: - Graphs

    @Test func theTemperatureGraphHasALineForEachRecordedGroup() async {
        defer { store.cleanUp() }
        let monitor = await monitor()
        let chart = SensorsDropdown.temperatureChart(
            sensors: monitor.model.sensors, hidden: [], unit: { .celsius })
        #expect(chart.seriesKeys == ["temperature.hottest", "temperature.cpu", "temperature.gpu"])
        #expect(!chart.isFilled, "several areas would cover each other")
        #expect(chart.lines.map(\.wellID) == ["temperature", nil, nil])
        let lines = SensorsDropdown.temperatureLines(chart, model: monitor.model, unit: .celsius)
        #expect(lines.map(\.seriesKey) == chart.seriesKeys)
        #expect(lines.map(\.samples) == [[62], [58], [52]])
        #expect(lines.first?.text == Formatters.temperature(celsius: 62, unit: .celsius))
        let alone = SensorsDropdown.temperatureChart(sensors: [], hidden: [], unit: { .celsius })
        #expect(alone.seriesKeys == ["temperature.hottest"] && alone.isFilled)
    }

    @Test func theFanGraphHasALineForEachFan() async {
        defer { store.cleanUp() }
        let monitor = await monitor()
        let chart = SensorsDropdown.fansChart(count: 2)
        #expect(chart.seriesKeys == ["fans.0", "fans.1"])
        let lines = SensorsDropdown.fanLines(chart, model: monitor.model)
        #expect(lines.map(\.samples) == [[1_860], [1_994]])
        #expect(lines.map(\.text) == [SensorFormat.rpm(1_860), SensorFormat.rpm(1_994)])
    }

    @Test func theGraphsShowTheRecordedHistory() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        let selection = HistoryRangeSelection()
        selection.setRange(.day, of: "temperature")
        selection.setRange(.week, of: "fans")
        let now = Int64(Date.now.timeIntervalSince1970)
        let points = (0..<24).map { hour in
            HistoryPoint(time: now + Int64(hour - 24) * 3600, min: 40, average: 50, max: 60, count: 1)
        }
        let source = DropdownHistorySource(
            feature: "sensors", charts: monitor.historyCharts, selection: selection,
            load: { keys, _ in .points(Dictionary(uniqueKeysWithValues: keys.map { ($0, points) })) },
            openWindow: {}, openSettings: {})
        let said = try await HostedView(monitor.detailView.environment(\.historySource, source))
            .elements { $0.filter { $0.spoken.contains("average") && $0.spoken.contains("last") }.count >= 2 }
            .map(\.spoken)
        #expect(said.contains { $0.hasPrefix("Temperature history, last 24 hours, Hottest: average") }, "\(said)")
        #expect(said.contains { $0.hasPrefix("Fans history, last 7 days, Fan 1: average") }, "\(said)")
    }

    /// A scale that follows the readings would draw 66° at the top edge, as if it were the most.
    @Test func theTemperatureGraphKeepsTheRingsScale() {
        let chart = SensorsDropdown.temperatureChart(sensors: boardSensors, hidden: [], unit: { .celsius })
        #expect(chart.scale == .fixed(20...105))
    }

    /// Two areas would cover each other; lines in two colours don't. The first is the bars' blue.
    @Test func severalFansAreLinesInColoursOfTheirOwn() {
        let chart = SensorsDropdown.fansChart(count: 2)
        #expect(!chart.isFilled)
        #expect(chart.lines.map(\.color) == [GaugeColor.capacity, .orange])
        #expect(SensorsDropdown.fansChart(count: 1).isFilled)
    }

    // MARK: - Combined

    @Test func anOpenBlockOfCombinedShowsTheTemperatureHistory() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        #expect(SensorsDropdown.sections.filter(\.isInCombined).map(\.id) == ["graph"])
        let block = try #require(monitor.combinedDetail)
        let said = try await said(block)
        #expect(said.contains("Temperature history"), "\(said)")
        // The graph has no legend there, so only the line of the ring above it.
        #expect(said.contains("Hottest") && !said.contains("CPU") && !said.contains("SoC"), "\(said)")
        #expect(!said.contains("Fans history") && !said.contains("CPU, average of"), "\(said)")
    }

    /// The overview needs the hottest sensor, the fans and the GPU, which the closed read has.
    @Test func theSummaryReadsNoMoreThanTheMenuBar() async {
        defer { store.cleanUp() }
        let reader = FakeSensorReader()
        let monitor = SensorsMonitor(
            reader: reader, preferences: SensorsPreferences(defaults: store.defaults),
            temperatureUnit: { .celsius }, settings: SettingsStore(defaults: store.defaults))
        monitor.summaryDidOpen()
        let deadline = ContinuousClock.now + .seconds(10)
        while reader.readCount == 0, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(reader.includeAllRequests == [false])
        #expect(!monitor.model.includeAll)
        monitor.summaryDidClose()
    }

    // MARK: - Saved layouts

    @Test func aLayoutSavedByTheOldDropdownKeepsItsOrderAndColour() async throws {
        defer { store.cleanUp() }
        let colour = RGBAColor(red: 1, green: 0, blue: 0)
        SettingsStore(defaults: store.defaults).setDropdownColor(colour, featureID: "sensors", wellID: "temperature")
        #expect(store.defaults.object(forKey: "dropdown.sensors.color.temperature") != nil)
        let saved = ["dropdown.sensors.sections": ["temperatures", "graph", "fansGraph", "fans", "apps"]]
        let monitor = await monitor(saved: saved)
        let said = try await said(monitor.detailView)
        let temperatures = try #require(said.range(of: "CPU, average of 2"))
        let history = try #require(said.range(of: "Temperature history"))
        #expect(temperatures.lowerBound < history.lowerBound, "\(said)")
        #expect(monitor.dropdownCustomization?.palette.override("temperature") != nil)
    }
}
