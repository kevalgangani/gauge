import GaugeCore
import Observation
import SwiftUI

/// The time a dropdown's graph covers: the last minutes from the module's own samples, or longer
/// from the recorded history.
public enum GraphRange: Hashable, CaseIterable, Sendable {
    case live, hour, day, week, month

    /// The recorded range; nil for the live one.
    public var stored: HistoryRange? {
        switch self {
        case .live: nil
        case .hour: .hour
        case .day: .day
        case .week: .week
        case .month: .month
        }
    }

    /// The range's name in a graph's menu.
    public var title: LocalizedStringResource {
        switch self {
        case .live: LocalizedStringResource("Last 10 min", bundle: .gaugeUI)
        case .hour: LocalizedStringResource("Last hour", bundle: .gaugeUI)
        case .day: LocalizedStringResource("Last 24 hours", bundle: .gaugeUI)
        case .week: LocalizedStringResource("Last 7 days", bundle: .gaugeUI)
        case .month: LocalizedStringResource("Last 30 days", bundle: .gaugeUI)
        }
    }

    /// How many samples, one every `interval` seconds, the live range covers.
    public static func liveSampleCount(interval: Double) -> Int {
        let minutes = 10.0
        guard interval.isFinite, interval > 0 else { return 2 }
        return max(Int((minutes * 60 / interval).rounded()), 2)
    }
}

extension EnvironmentValues {
    /// Seconds between two samples, which the app sets from the update speed. A graph works out
    /// from it how many samples ten minutes are.
    @Entry public var samplingInterval = 2.0
}

/// The ranges the user picked, kept until Gauge quits: one for each graph, and one for the history
/// window.
@MainActor
@Observable
public final class HistoryRangeSelection {
    /// The history window's range; 24 hours until the user picks another.
    public var windowRange: HistoryRange = .day
    private var ranges: [String: GraphRange] = [:]
    /// The graphs that have found something recorded to open at, and what each graph last loaded: a
    /// dropdown that is built again draws them in its first frame.
    var recordedCharts: Set<String> = []
    @ObservationIgnored var lastLoads: [String: HistoryFeed.Loaded] = [:]
    /// How often what was recorded has been deleted. A graph starts over when it changes, so it never
    /// draws what it had loaded before.
    public private(set) var deletions = 0

    /// The recorded history is gone, as the person cleared it or turned it off: nothing of it is
    /// drawn again.
    public func forgetRecorded() {
        recordedCharts = []
        lastLoads = [:]
        deletions += 1
    }

    /// Keeps `loaded` for a graph built later, if it has points to draw.
    func remember(_ loaded: HistoryFeed.Loaded?, of chartID: String) {
        lastLoads[chartID] = loaded?.hasPoints == true ? loaded : nil
    }

    /// A selection with every graph live.
    public init() {}

    /// The range of the graph with a ``HistoryChartSpec/id``; live until the user picks another.
    public func range(of chartID: String) -> GraphRange { ranges[chartID] ?? .live }

    /// The range the user picked for the graph `chartID`; nil while they picked none.
    func pickedRange(of chartID: String) -> GraphRange? { ranges[chartID] }

    /// Shows `range` in the graph `chartID`.
    public func setRange(_ range: GraphRange, of chartID: String) { ranges[chartID] = range }
}
