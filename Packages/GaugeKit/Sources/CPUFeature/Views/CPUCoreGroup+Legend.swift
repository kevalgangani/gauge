import GaugeCore
import GaugeUI

/// How the dropdown writes the kinds of cores, in the Cores section or under the ring.
extension CPUCoreGroup {
    /// The kinds of cores of `model`'s Mac with their latest loads.
    @MainActor static func groups(of model: CPUModel) -> [CPUCoreGroup] {
        groups(perCore: model.displayedLoad?.perCore, topology: model.topology)
    }

    /// The key to the colours of the ring and the bars; empty for a single kind, which needs none.
    @MainActor static func legend(of model: CPUModel) -> [LegendItem] {
        let groups = groups(of: model)
        guard groups.count > 1 else { return [] }
        return groups.map { LegendItem(color: $0.color, label: $0.countedName, value: $0.text(in: model)) }
    }

    /// How busy the group is, or what stands in for it.
    @MainActor func text(in model: CPUModel) -> String {
        model.loadState.text(model.displayedLoad == nil ? nil : Formatters.percent(load))
    }
}
