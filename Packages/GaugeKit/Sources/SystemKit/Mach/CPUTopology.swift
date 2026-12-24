import Darwin
import Foundation
import IOKit

/// The kind of a CPU core on Apple Silicon.
public enum CoreKind: Sendable, Hashable {
    /// A power-efficient core.
    case efficiency
    /// A high-performance core; the slower kind next to ``super`` cores.
    case performance
    /// The fastest kind of the M5 family.
    case `super`
    /// A kind Gauge doesn't know, with macOS's name for it.
    case other(String)
    /// A core of a chip whose cores can't be told apart.
    case unknown

    /// The kind macOS calls `name`.
    init(name: String) {
        self =
            switch name {
            case "Efficiency": .efficiency
            case "Performance": .performance
            case "Super": .super
            default: .other(name)
            }
    }
}

/// The chip's name and its cores, grouped by kind.
public struct CPUTopology: Sendable, Equatable {
    /// The cores of one kind.
    public struct CoreGroup: Sendable, Equatable {
        /// Their kind.
        public let kind: CoreKind
        /// Which they are, in the order `HostCPU.perCoreTicks()` returns them; ascending.
        public let cores: [Int]

        /// Creates a group.
        public init(kind: CoreKind, cores: [Int]) {
            self.kind = kind
            self.cores = cores
        }
    }

    /// Marketing name such as "Apple M4 Max"; "Apple Silicon" when it cannot be read.
    public let chipName: String
    /// The kinds of cores, slowest first; a single one when they can't be told apart.
    public let groups: [CoreGroup]

    /// Creates a topology.
    public init(chipName: String, groups: [CoreGroup]) {
        self.chipName = chipName
        self.groups = groups
    }

    /// Creates a topology whose cores are numbered one kind after the other, in the order of `kinds`.
    public init(chipName: String, kinds: [(kind: CoreKind, count: Int)]) {
        var next = 0
        self.init(
            chipName: chipName,
            groups: kinds.map { kind, count in
                defer { next += count }
                return CoreGroup(kind: kind, cores: Array(next..<next + count))
            })
    }

    /// Total number of logical cores.
    public var coreCount: Int { groups.map(\.cores.count).reduce(0, +) }
}

// MARK: - Reading it from the system

extension CPUTopology {
    /// One performance level as `sysctl` describes it.
    struct ReportedLevel {
        let name: String?
        let coreCount: Int?
    }

    /// Reads the topology of this Mac.
    public static func current() -> CPUTopology {
        let levels = (0..<(sysctlInt("hw.nperflevels") ?? 0)).map { level in
            ReportedLevel(
                name: sysctlString("hw.perflevel\(level).name"),
                coreCount: sysctlInt("hw.perflevel\(level).logicalcpu"))
        }
        return make(
            brand: sysctlString("machdep.cpu.brand_string"), levels: levels, clusterTypes: clusterTypes(),
            logicalCores: sysctlInt("hw.logicalcpu") ?? 1)
    }

    /// Builds a topology from what the system says.
    ///
    /// The cores are one group when the levels don't tell them apart: without a name and a number for
    /// each, with the same name twice, or when they don't add up to all cores, as may happen in a
    /// virtual Mac. No name is better than a wrong one.
    ///
    /// - Parameters:
    ///   - levels: The kinds of cores, fastest first.
    ///   - clusterTypes: A letter for the kind of each core, in core order.
    ///   - logicalCores: How many cores there are.
    static func make(
        brand: String?, levels: [ReportedLevel], clusterTypes: [String], logicalCores: Int
    ) -> CPUTopology {
        let chipName = brand.flatMap { $0.isEmpty ? nil : $0 } ?? "Apple Silicon"
        let slowestFirst = levels.reversed().filter { $0.coreCount != 0 }
        let names = slowestFirst.compactMap(\.name).filter { !$0.isEmpty }
        let counts = slowestFirst.compactMap(\.coreCount)
        guard !counts.isEmpty, counts.count == slowestFirst.count, Set(names).count == slowestFirst.count,
            counts.reduce(0, +) == logicalCores
        else {
            return CPUTopology(chipName: chipName, kinds: [(.unknown, max(logicalCores, 0))])
        }
        if let cores = cores(ofLevels: Array(zip(names, counts)), clusterTypes: clusterTypes) {
            return CPUTopology(
                chipName: chipName,
                groups: zip(names, cores).map { CoreGroup(kind: CoreKind(name: $0), cores: $1) })
        }
        // The kernel numbers the slowest cores first on every chip known, except where two chips are one.
        return CPUTopology(chipName: chipName, kinds: zip(names, counts).map { (CoreKind(name: $0), $1) })
    }

    /// Which cores each of `levels` has, or nil when `clusterTypes` doesn't settle it.
    ///
    /// Apple doesn't document the letters. So a level takes the one that as many cores have as it has.
    /// Only where two have equally many, as on an M1, does the letter have to be the first of the name.
    private static func cores(
        ofLevels levels: [(name: String, count: Int)], clusterTypes: [String]
    ) -> [[Int]]? {
        let byType = Dictionary(grouping: clusterTypes.indices) { clusterTypes[$0] }
        guard byType.values.map(\.count).sorted() == levels.map(\.count).sorted() else { return nil }
        let cores = levels.compactMap { level in
            let candidates = byType.filter { $0.value.count == level.count }
            return candidates.count == 1 ? candidates.first?.value : candidates[String(level.name.prefix(1))]
        }
        // Two levels can't have the same cores.
        return Set(cores.joined()).count == clusterTypes.count ? cores : nil
    }

    /// The kind of each core as the I/O Registry has it, in core order: a letter such as "E" or "P".
    /// Empty when it doesn't say for all of them.
    static func clusterTypes() -> [String] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return [] }
        defer { IOObjectRelease(cpus) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, kIODeviceTreePlane, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var types: [Int: String] = [:]
        while case let core = IOIteratorNext(iterator), core != 0 {
            defer { IOObjectRelease(core) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(core, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            guard let index = property("logical-cpu-id") as? Int, let type = property("cluster-type") as? Data,
                let letter = String(bytes: type.prefix { $0 != 0 }, encoding: .utf8)
            else { return [] }
            types[index] = letter
        }
        let inOrder = types.keys.sorted()
        // A gap would put every core after it in the wrong place.
        return inOrder == Array(0..<inOrder.count) ? inOrder.compactMap { types[$0] } : []
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(bytes: bytes, encoding: .utf8)
    }
}
