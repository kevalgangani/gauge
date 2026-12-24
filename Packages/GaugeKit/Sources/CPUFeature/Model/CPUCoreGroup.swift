import GaugeUI
import SwiftUI
import SystemKit

/// The cores of one kind and how busy they are: a block of bars in the dropdown and a segment of
/// its ring.
struct CPUCoreGroup: Equatable {
    /// One core of the group.
    struct Core: Equatable {
        /// Its place in the group, counted from 1.
        let number: Int
        /// How busy it is, 0...1; `nil` if it slept all the time.
        let load: Double?
    }

    let kind: CoreKind
    /// The group's colour in the ring, the bars and the names under them.
    let color: Color
    /// In kernel order; never empty.
    let cores: [Core]

    /// How busy the cores are on average, 0...1. Those that slept don't count.
    var load: Double {
        let loads = cores.compactMap(\.load)
        return loads.isEmpty ? 0 : loads.reduce(0, +) / Double(loads.count)
    }

    /// The groups of a chip, slowest cores first; a single one when its cores can't be told apart.
    ///
    /// `perCore` has each core's load in kernel order. Without it every core is there but idle, so
    /// what is drawn keeps its shape.
    static func groups(perCore: [Double?]?, topology: CPUTopology) -> [CPUCoreGroup] {
        var others = GaugeColor.otherCores[...]
        return topology.groups.compactMap { group in
            // A read can have fewer cores than the chip.
            let loads = perCore.map { loads in group.cores.filter(loads.indices.contains).map { loads[$0] } }
            let shown = loads ?? group.cores.map { _ in nil }
            guard !shown.isEmpty else { return nil }
            return CPUCoreGroup(
                kind: group.kind,
                color: topology.groups.count == 1 ? GaugeColor.capacity : color(of: group.kind, others: &others),
                cores: shown.enumerated().map { Core(number: $0 + 1, load: $1.map { min(max($0, 0), 1) }) })
        }
    }

    /// The colour of `kind` beside other kinds; a new one takes the next of `others`.
    private static func color(of kind: CoreKind, others: inout ArraySlice<Color>) -> Color {
        switch kind {
        case .efficiency: GaugeColor.efficiencyCores
        case .performance, .unknown: GaugeColor.capacity
        case .super: GaugeColor.superCores
        case .other: others.popFirst() ?? .gray
        }
    }
}
