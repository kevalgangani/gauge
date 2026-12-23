import SystemKit

/// The cores of one kind and how busy they are: a block of bars in the dropdown and a segment of
/// its ring.
struct CPUCoreGroup: Equatable {
    /// One core of the group.
    struct Core: Equatable {
        /// Its place in the group, counted from 1.
        let number: Int
        /// How busy it is, 0...1.
        let load: Double
    }

    let kind: CoreKind
    /// In kernel order; never empty.
    let cores: [Core]

    /// How busy the cores are on average, 0...1.
    var load: Double { cores.map(\.load).reduce(0, +) / Double(cores.count) }

    /// The groups of a chip, efficiency cores first; a single one when its cores can't be told apart.
    ///
    /// `perCore` has each core's load in kernel order. Without it every core is there but idle, so
    /// what is drawn keeps its shape.
    static func groups(perCore: [Double]?, topology: CPUTopology) -> [CPUCoreGroup] {
        let loads = perCore ?? Array(repeating: 0, count: topology.coreCount)
        let byKind = Dictionary(grouping: loads.indices) { topology.coreKind(atIndex: $0) }
        return [CoreKind.efficiency, .performance].compactMap { kind in
            byKind[kind].map { indices in
                CPUCoreGroup(
                    kind: kind,
                    cores: indices.enumerated().map { place, index in
                        Core(number: place + 1, load: min(max(loads[index], 0), 1))
                    })
            }
        }
    }
}
