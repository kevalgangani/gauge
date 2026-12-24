import Foundation
import GaugeCore
import GaugeUI
import SystemKit

/// One of the GPU's stages, which it reports beside its overall utilisation.
struct GPUStage: Identifiable {
    let id: String
    let title: LocalizedStringResource
    let symbolName: String
    let utilization: KeyPath<GPUStatistics, Double?>
}

extension GPUModel {
    private static let stages = [
        GPUStage(
            id: "renderer", title: LocalizedStringResource("Renderer", bundle: .gpuFeature), symbolName: "cube",
            utilization: \.rendererUtilization),
        GPUStage(
            id: "tiler", title: LocalizedStringResource("Tiler", bundle: .gpuFeature), symbolName: "square.grid.2x2",
            utilization: \.tilerUtilization),
    ]

    /// The stages this GPU reports, also while there is no reading.
    var reportedStages: [GPUStage] { Self.stages.filter { known?[keyPath: $0.utilization] != nil } }

    /// The utilisation of `stage`, or what stands in for it.
    func text(_ stage: GPUStage) -> String { text(statistics?[keyPath: stage.utilization]) }

    /// `share` as a percentage; nothing while loading, "—" after a failed read.
    func text(_ share: Double?) -> String { loadState.text(share.map { Formatters.percent($0) }) }
}
