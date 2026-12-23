import AppKit
import Foundation
import GaugeCore
import GaugeFeatures
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins where the dropdowns' graphs find recorded history: only while history is on, the store is
/// open and the feature has charts; ranges kept for the whole session; the window with all of a
/// module's charts; and the recorder's answer mapped onto what the history views draw.
@MainActor
@Suite(.serialized)
final class HistorySourceTests {
    private let defaults: UserDefaults
    private let settings: SettingsStore

    init() throws {
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.HistorySourceTests"

    /// The windows shown, none of which come on screen.
    private var presented: [NSWindow] = []

    private func makeController(recorder: HistoryRecorder?) -> StatusBarController {
        StatusBarController(
            features: [], settings: settings, sampler: Sampler(interval: .seconds(5)), historyRecorder: recorder,
            historyWindow: HistoryWindowController { [weak self] in self?.presented.append($0) })
    }

    /// A recorder with history on whose store has been opened.
    private func openRecorder() async -> HistoryRecorder {
        let recorder = HistoryRecorder(sources: [], isEnabled: true) { EmptyHistoryStore() }
        recorder.start(sampler: Sampler())
        _ = await recorder.points(seriesKeys: [], range: .hour)
        return recorder
    }

    @Test func historyIsOfferedOnlyOnceTheStoreIsOpen() async {
        let recorder = HistoryRecorder(sources: [], isEnabled: true) { EmptyHistoryStore() }
        let controller = makeController(recorder: recorder)
        #expect(controller.historySource(for: ChartFeature(chartCount: 1)) == nil)
        recorder.start(sampler: Sampler())
        _ = await recorder.points(seriesKeys: [], range: .hour)
        #expect(recorder.isAvailable)
        let source = controller.historySource(for: ChartFeature(chartCount: 1))
        #expect(source?.feature == ChartFeature.id)
        #expect(source?.charts.count == 1)
        recorder.stop()
    }

    @Test func aFeatureWithoutChartsHasNoHistory() async {
        let recorder = await openRecorder()
        #expect(makeController(recorder: recorder).historySource(for: ChartFeature(chartCount: 0)) == nil)
        recorder.stop()
    }

    @Test func thereIsNoneWhileHistoryIsOff() {
        let recorder = HistoryRecorder(sources: [], isEnabled: false) { EmptyHistoryStore() }
        #expect(makeController(recorder: recorder).historySource(for: ChartFeature(chartCount: 1)) == nil)
    }

    @Test func thereIsNoneWithoutARecorder() {
        #expect(makeController(recorder: nil).historySource(for: ChartFeature(chartCount: 1)) == nil)
    }

    /// A pick in one dropdown is still there when it opens again.
    @Test func theRangesAreKeptForTheSession() async throws {
        let recorder = await openRecorder()
        let controller = makeController(recorder: recorder)
        let first = try #require(controller.historySource(for: ChartFeature(chartCount: 1)))
        first.selection.setRange(.week, of: "chart0")
        let second = try #require(controller.historySource(for: ChartFeature(chartCount: 1)))
        #expect(second.selection.range(of: "chart0") == .week)
        recorder.stop()
    }

    @Test func theUpdateSpeedReachesTheGraphs() {
        #expect(makeController(recorder: nil).samplingInterval == 5)
    }

    /// Where history is turned on, when a graph or the window says that it is off.
    @Test func itsButtonOpensTheGeneralPage() async throws {
        let recorder = await openRecorder()
        let controller = makeController(recorder: recorder)
        var pages: [SettingsDestination.Page] = []
        controller.itemActions.openSettingsPage = { pages.append($0) }
        try #require(controller.historySource(for: ChartFeature(chartCount: 1))).openSettings()
        #expect(pages == [.general])
        recorder.stop()
    }

    // MARK: The window

    @Test func theWindowShowsOneModuleAtATime() async throws {
        let recorder = await openRecorder()
        let controller = makeController(recorder: recorder)
        controller.showHistoryWindow(for: ChartFeature(chartCount: 1))
        let window = try #require(controller.historyWindow.window)
        #expect(window.title == "Charts history")
        #expect(controller.historyWindow.featureID == ChartFeature.id)
        try #require(controller.historySource(for: OtherChartFeature())).openWindow()
        #expect(controller.historyWindow.window === window)
        #expect(window.title == "Others history")
        #expect(presented.count == 2)
        window.close()
        #expect(controller.historyWindow.window == nil)
        recorder.stop()
    }

    @Test func theWindowGrowsWithItsCharts() {
        #expect(HistoryWindowController.size(chartCount: 1, visibleHeight: 1_000) == CGSize(width: 660, height: 330))
        #expect(HistoryWindowController.size(chartCount: 3, visibleHeight: 1_000).height == 730)
        #expect(HistoryWindowController.size(chartCount: 5, visibleHeight: 700).height == 620)
    }

    @Test func withoutHistoryNoWindowOpens() {
        let controller = makeController(recorder: nil)
        controller.showHistoryWindow(for: ChartFeature(chartCount: 1))
        #expect(controller.historyWindow.window == nil)
    }

    /// Battery's charge and power, and Sensors' temperatures and fans, which 1.7.0 showed on hover.
    @Test(arguments: ["battery", "sensors"] as [FeatureID])
    func theWindowHasEveryChartOfTheModule(id: FeatureID) async throws {
        let recorder = await openRecorder()
        let feature = try #require(FeatureRegistry.makeAll(migrating: defaults).first { $0.featureID == id })
        let source = try #require(makeController(recorder: recorder).historySource(for: feature))
        #expect(source.charts.map(\.id) == feature.historyCharts.map(\.id))
        if id == "battery" { #expect(source.charts.map(\.id) == ["battery.charge", "battery.power"]) }
        recorder.stop()
    }

    @Test func loadResultMapsTheRecorderOutcome() {
        let points = ["a": [HistoryPoint(time: 0, min: 1, average: 1, max: 1, count: 1)]]
        guard case .points(let mapped) = HistoryLoading.loadResult(.success(points)) else {
            Issue.record("Expected points")
            return
        }
        #expect(mapped == points)
        guard case .off = HistoryLoading.loadResult(.failure(.off)) else {
            Issue.record("Expected off")
            return
        }
        guard case .unavailable = HistoryLoading.loadResult(.failure(.unavailable)) else {
            Issue.record("Expected unavailable")
            return
        }
    }

    @Test func theLoaderReadsTheRecorder() async {
        let off = HistoryRecorder(sources: [], isEnabled: false) { EmptyHistoryStore() }
        guard case .off = await HistoryLoading.loader(recorder: off)(["a"], .day) else {
            Issue.record("Expected off")
            return
        }
        let recorder = await openRecorder()
        guard case .points(let points) = await HistoryLoading.loader(recorder: recorder)(["a"], .day) else {
            Issue.record("Expected points")
            return
        }
        #expect(points.isEmpty)
        recorder.stop()
    }
}

/// A store with no rows.
private actor EmptyHistoryStore: HistoryStoring {
    func write(_ buckets: [SeriesBucket], flushedThrough: Int64, now: Int64) {}
    func points(seriesKeys: [String], range: HistoryRange, from start: Int64, to end: Int64)
        -> [String: [HistoryPoint]]
    { [:] }
    func purge(after now: Int64) {}
    func lastWriteTime() -> Int64? { nil }
    func clear() {}
    func deleteFiles() {}
}

/// A feature with `chartCount` history charts.
@MainActor
private final class ChartFeature: Feature {
    static let id: FeatureID = "charts"
    static let displayName: LocalizedStringResource = "Charts"
    static let symbolName = "circle"

    let isAvailable = true
    private let chartCount: Int

    init(chartCount: Int) {
        self.chartCount = chartCount
    }

    var historyCharts: [HistoryChartSpec] {
        (0..<chartCount).map { index in
            HistoryChartSpec(
                id: "chart\(index)", title: "Chart",
                layout: .lines([HistoryLine(seriesKey: "charts.\(index)", label: "Line", color: .blue)]),
                scale: .peak(floor: 1), format: { "\($0)" })
        }
    }

    var menuBarItems: [MenuBarItem] { [] }
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}

/// Another feature with two history charts.
@MainActor
private final class OtherChartFeature: Feature {
    static let id: FeatureID = "others"
    static let displayName: LocalizedStringResource = "Others"
    static let symbolName = "circle"

    let isAvailable = true

    var historyCharts: [HistoryChartSpec] {
        ["a", "b"].map { key in
            HistoryChartSpec(
                id: key, title: "Chart",
                layout: .lines([HistoryLine(seriesKey: "others.\(key)", label: "Line", color: .blue)]),
                scale: .peak(floor: 1), format: { "\($0)" })
        }
    }

    var menuBarItems: [MenuBarItem] { [] }
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
