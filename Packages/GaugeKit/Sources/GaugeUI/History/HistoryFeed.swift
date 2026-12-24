import GaugeCore
import Observation
import SwiftUI

/// Loads recorded history and keeps it current, for the history window and for a dropdown's graph.
@MainActor
@Observable
final class HistoryFeed {
    /// One load: what came back, for which range and charts, and when.
    struct Loaded {
        let result: HistoryLoadResult
        let key: HistoryRefreshKey
        let now: Date

        var range: HistoryRange { key.range }
        /// Whether anything recorded came back.
        var hasPoints: Bool {
            guard case .points(let points) = result else { return false }
            return points.values.contains { !$0.isEmpty }
        }
    }

    /// The latest load. Read it with ``current(for:)``, which knows whether it still applies.
    private(set) var loaded: Loaded?
    /// Whether another range fades in; false with Reduce Motion.
    @ObservationIgnored var animatesRangeChanges = false
    @ObservationIgnored private let wait: @Sendable (Duration) async throws -> Void

    /// Creates a feed, already holding `loaded` for previews and tests.
    ///
    /// - Parameter wait: Waits between two loads; throws when it is cancelled.
    init(
        loaded: Loaded? = nil,
        wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.loaded = loaded
        self.wait = wait
    }

    /// The latest load if it is of the charts in `key`, else nil. One of another range counts: it
    /// stays on screen until the new range has loaded.
    func current(for key: HistoryRefreshKey) -> Loaded? {
        guard let loaded, loaded.key.charts == key.charts else { return nil }
        return loaded
    }

    /// Loads `key` now, then every 10 s (one hour) or 60 s until the task is cancelled, because the
    /// range or the charts changed or the view went away.
    func run(_ key: HistoryRefreshKey, load: HistoryLoader) async {
        loaded = current(for: key)
        var animates = animatesRangeChanges && loaded != nil && loaded?.range != key.range
        while !Task.isCancelled {
            let result = await load(key.seriesKeys, key.range)
            guard !Task.isCancelled else { return }
            withAnimation(animates ? .default : nil) {
                loaded = Loaded(result: result, key: key, now: .now)
            }
            animates = false
            do {
                try await wait(Self.refreshInterval(for: key.range))
            } catch {
                return
            }
        }
    }

    /// The time between two loads of `range`: the last hour has a new point every 2 s, the others
    /// at most one a minute.
    static func refreshInterval(for range: HistoryRange) -> Duration {
        range == .hour ? .seconds(10) : .seconds(60)
    }
}

/// What a load depends on: the range, and which charts and series it is for.
struct HistoryRefreshKey: Hashable {
    /// One chart's identity: its id and the series it draws.
    struct Chart: Hashable {
        let id: String
        let seriesKeys: [String]
    }

    let range: HistoryRange
    let charts: [Chart]

    init(range: HistoryRange, charts: [HistoryChartSpec]) {
        self.range = range
        self.charts = charts.map { Chart(id: $0.id, seriesKeys: $0.seriesKeys) }
    }

    /// Every series to load, in chart order.
    var seriesKeys: [String] { charts.flatMap(\.seriesKeys) }
}
