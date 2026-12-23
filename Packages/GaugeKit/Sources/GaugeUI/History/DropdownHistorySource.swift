import GaugeCore
import SwiftUI

/// Where a dropdown's graphs find the recorded history of their module. The app puts one in the
/// environment of each dropdown while history can be shown: it is on, the store is open, and the
/// module has charts.
public struct DropdownHistorySource {
    /// The module whose history this is.
    public let feature: FeatureID
    /// The module's charts. A ``HistorySection`` shows one of them, the history window all.
    public let charts: [HistoryChartSpec]
    /// The picked ranges, shared by every dropdown so they are kept until Gauge quits.
    public let selection: HistoryRangeSelection
    /// Fetches the buckets of the charts' series for a range.
    public let load: HistoryLoader
    /// Opens the window with all of the module's charts.
    public let openWindow: @MainActor () -> Void
    /// Opens the settings page with the "Keep history" control.
    public let openSettings: @MainActor () -> Void

    /// Creates a source.
    public init(
        feature: FeatureID, charts: [HistoryChartSpec], selection: HistoryRangeSelection,
        load: @escaping HistoryLoader, openWindow: @escaping @MainActor () -> Void,
        openSettings: @escaping @MainActor () -> Void
    ) {
        self.feature = feature
        self.charts = charts
        self.selection = selection
        self.load = load
        self.openWindow = openWindow
        self.openSettings = openSettings
    }
}

private struct DropdownHistorySourceKey: EnvironmentKey {
    static var defaultValue: DropdownHistorySource? { nil }
}

extension EnvironmentValues {
    /// The recorded history of the module whose dropdown this is; `nil` (the default) when there is
    /// none to show, so graphs offer only the last ten minutes.
    public var historySource: DropdownHistorySource? {
        get { self[DropdownHistorySourceKey.self] }
        set { self[DropdownHistorySourceKey.self] = newValue }
    }
}

extension View {
    /// Does nothing. History used to open beside the graph while the pointer rested on it; now a
    /// ``HistorySection`` has it in its range menu. Kept until every module's graph is one.
    public func showsHistoryOnHover(of feature: FeatureID) -> some View { self }
}
