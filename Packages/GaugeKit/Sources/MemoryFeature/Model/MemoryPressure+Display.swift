import SwiftUI

extension MemoryPressure {
    /// The level's name, for example "Normal".
    var title: LocalizedStringResource {
        switch self {
        case .normal: LocalizedStringResource("Normal", bundle: .memoryFeature)
        case .warning: LocalizedStringResource("Warning", bundle: .memoryFeature)
        case .critical: LocalizedStringResource("Critical", bundle: .memoryFeature)
        }
    }

    /// The symbol beside the level. A level that needs attention gets a warning triangle.
    var symbolName: String {
        switch self {
        case .normal: "waveform.path.ecg"
        case .warning, .critical: "exclamationmark.triangle.fill"
        }
    }
}
