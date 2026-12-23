import GaugeCore
import GaugeUI
import HistoryKit

/// Reads the history that graphs and the history window draw from the recorder.
enum HistoryLoading {
    /// A loader reading `recorder`'s buckets for the asked series and range.
    static func loader(recorder: HistoryRecorder) -> HistoryLoader {
        { keys, range in loadResult(await recorder.points(seriesKeys: keys, range: range)) }
    }

    /// Maps the recorder's answer onto what the history views draw.
    static func loadResult(_ result: Result<[String: [HistoryPoint]], HistoryLoadFailure>) -> HistoryLoadResult {
        switch result {
        case .success(let points): .points(points)
        case .failure(.off): .off
        case .failure(.unavailable): .unavailable
        }
    }
}
