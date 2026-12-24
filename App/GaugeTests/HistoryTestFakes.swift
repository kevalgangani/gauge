import AppKit
import GaugeCore
import GaugeUI
import HistoryKit
import SwiftUI

@testable import Gauge

/// A store with no rows.
actor EmptyHistoryStore: HistoryStoring {
    func write(_ buckets: [SeriesBucket], flushedThrough: Int64, now: Int64) {}
    func points(seriesKeys: [String], range: HistoryRange, from start: Int64, to end: Int64)
        -> [String: [HistoryPoint]]
    { [:] }
    func purge(after now: Int64) {}
    func lastWriteTime() -> Int64? { nil }
    func clear() {}
    func deleteFiles() {}
}

/// A store that counts `clear` and `deleteFiles` calls and keeps nothing.
actor CountingHistoryStore: HistoryStoring {
    private(set) var clearCount = 0
    private(set) var deleteCount = 0

    func write(_ buckets: [SeriesBucket], flushedThrough: Int64, now: Int64) {}
    func points(seriesKeys: [String], range: HistoryRange, from start: Int64, to end: Int64)
        -> [String: [HistoryPoint]]
    { [:] }
    func purge(after now: Int64) {}
    func lastWriteTime() -> Int64? { nil }
    func clear() { clearCount += 1 }
    func deleteFiles() { deleteCount += 1 }
}

/// A module with one recorded chart and a dropdown that notes whose history it reads.
@MainActor
class HistoryTestFeature: RelatedTestFeature {
    /// The module whose history the dropdown reads now; nil when it reads none.
    private(set) var historyRead: FeatureID?

    override var historyCharts: [HistoryChartSpec] {
        let id = featureID.rawValue
        let chart = HistoryChartSpec(
            id: id, title: "Chart",
            layout: .lines([HistoryLine(seriesKey: id, label: "Line", color: .blue)]),
            scale: .peak(floor: 1), format: { "\($0)" })
        return [chart]
    }

    override var detailView: AnyView {
        // With an identity of its own, or one module's view would become the next one's.
        AnyView(HistoryReader { [weak self] in self?.historyRead = $0 }.frame(width: 100, height: 40).id(featureID))
    }
}

/// Another one, to show in place of the first.
@MainActor
final class OtherHistoryTestFeature: HistoryTestFeature {
    override static var id: FeatureID { "side" }
    override static var displayName: LocalizedStringResource { "Side" }
}

/// Reads whatever history is in the environment, for as long as macOS lets it, as a graph on a
/// recorded range does.
private struct HistoryReader: View {
    /// Told whose history it reads now; nil once it stops.
    let report: @MainActor (FeatureID?) -> Void
    @Environment(\.historySource) private var source

    var body: some View {
        Color.clear.task(id: source?.feature) {
            guard let feature = source?.feature else { return }
            report(feature)
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)) }
            report(nil)
        }
    }
}

extension DockPresence {
    /// One that leaves the test host without a Dock icon and `show` to the test.
    static func quiet(_ show: @escaping @MainActor (NSWindow) -> Void = { _ in }) -> DockPresence {
        DockPresence(setPolicy: { _ in }, bringToFront: show)
    }
}
