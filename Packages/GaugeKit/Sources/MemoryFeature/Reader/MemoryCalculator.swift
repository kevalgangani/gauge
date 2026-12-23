import SystemKit

/// Memory use derived from VM statistics, following Activity Monitor's definitions.
public struct MemoryUsage: Sendable, Equatable {
    /// Installed physical memory.
    public let physicalBytes: UInt64
    /// App memory: anonymous pages minus purgeable ones.
    public let appBytes: UInt64
    /// Wired memory.
    public let wiredBytes: UInt64
    /// Memory occupied by the compressor.
    public let compressedBytes: UInt64
    /// Cached files: file-backed plus purgeable pages.
    public let cachedBytes: UInt64
    /// Memory used: App + Wired + Compressed (with inactive memory counted as free, only
    /// the active part of App).
    public let usedBytes: UInt64
    /// `usedBytes` as a fraction of physical memory, in 0...1.
    public let usedFraction: Double

    /// Physical memory not counted as used.
    public var freeBytes: UInt64 { physicalBytes > usedBytes ? physicalBytes - usedBytes : 0 }

    /// The part of App counted as used: all of it, or only the active part with inactive memory
    /// counted as free. With Wired and Compressed it adds up to `usedBytes`.
    var usedAppBytes: UInt64 {
        let others = wiredBytes + compressedBytes
        return usedBytes > others ? usedBytes - others : 0
    }

    /// `bytes` as a fraction of physical memory, in 0...1; 0 when physical memory is unknown.
    func fraction(of bytes: UInt64) -> Double { clampedRatio(bytes, physicalBytes) }

    /// Creates a usage value.
    public init(
        physicalBytes: UInt64, appBytes: UInt64, wiredBytes: UInt64, compressedBytes: UInt64, cachedBytes: UInt64,
        usedBytes: UInt64, usedFraction: Double
    ) {
        self.physicalBytes = physicalBytes
        self.appBytes = appBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.cachedBytes = cachedBytes
        self.usedBytes = usedBytes
        self.usedFraction = usedFraction
    }
}

// MARK: - Pure calculations

/// Returns `part / whole` clamped to 0...1, or 0 when `whole` is 0 (never NaN).
private func clampedRatio(_ part: UInt64, _ whole: UInt64) -> Double {
    whole == 0 ? 0 : min(Double(part) / Double(whole), 1)
}

/// Computes memory use from page counts; every count is pages × page size.
///
/// With `countsInactiveAsFree`, app memory the system hasn't used recently counts as free:
/// only as much app memory as there are active pages counts as used. The App row of the
/// breakdown is the same either way.
func memoryUsage(
    from statistics: VMStatistics, physicalBytes: UInt64, countsInactiveAsFree: Bool = false
) -> MemoryUsage {
    let page = statistics.pageSize
    let internalPages = statistics.internalPages
    let appPages = internalPages > statistics.purgeablePages ? internalPages - statistics.purgeablePages : 0
    let app = appPages * page
    let wired = statistics.wiredPages * page
    let compressed = statistics.compressorPages * page
    let cached = (statistics.externalPages + statistics.purgeablePages) * page
    let usedApp = countsInactiveAsFree ? min(app, statistics.activePages * page) : app
    let used = usedApp + wired + compressed
    return MemoryUsage(
        physicalBytes: physicalBytes, appBytes: app, wiredBytes: wired, compressedBytes: compressed,
        cachedBytes: cached, usedBytes: used, usedFraction: clampedRatio(used, physicalBytes))
}

/// Pages read in and written out per second over the last sampling interval.
public struct PageRates: Sendable, Equatable {
    /// Pages read in from disk per second.
    public let pageInsPerSecond: Double
    /// Pages written out to disk per second.
    public let pageOutsPerSecond: Double

    /// Creates a rate pair.
    public init(pageInsPerSecond: Double, pageOutsPerSecond: Double) {
        self.pageInsPerSecond = pageInsPerSecond
        self.pageOutsPerSecond = pageOutsPerSecond
    }
}

/// The paging rates between two statistics `seconds` apart; `nil` for no time between them.
/// A counter that went backwards (a reset) reads as no paging. Page-outs include memory
/// written to the swap file, which macOS counts apart (`swapouts`).
func pageRates(from old: VMStatistics, to new: VMStatistics, seconds: Double) -> PageRates? {
    guard seconds > 0 else { return nil }
    func rate(_ old: UInt64, _ new: UInt64) -> Double { new > old ? Double(new - old) / seconds : 0 }
    return PageRates(
        pageInsPerSecond: rate(old.pageins, new.pageins),
        pageOutsPerSecond: rate(old.pageouts, new.pageouts) + rate(old.swapouts, new.swapouts))
}

/// The memory of a row in the process list, by both measures.
public struct ProcessMemoryAmount: Sendable, Equatable {
    /// Physical footprint, in bytes.
    public let footprint: UInt64
    /// Resident size, in bytes.
    public let resident: UInt64

    /// Creates an amount.
    public init(footprint: UInt64, resident: UInt64) {
        self.footprint = footprint
        self.resident = resident
    }

    /// Both measures added up. Resident sizes count memory the processes share once for each.
    static func + (lhs: Self, rhs: Self) -> Self {
        Self(footprint: lhs.footprint + rhs.footprint, resident: lhs.resident + rhs.resident)
    }
}

/// The `limit` largest processes by `measure`, or apps with their helpers when `groupsByApp`
/// is on, largest first; ties broken by pid so the order is stable.
func topProcesses(
    _ footprints: [ProcessMemoryFootprint], owners: ProcessOwners = .none, groupsByApp: Bool = false, limit: Int,
    by measure: ProcessMemory = .footprint
) -> [ProcessListRow<ProcessMemoryAmount>] {
    let samples = footprints.map {
        ProcessSample(
            pid: $0.pid, name: $0.name, value: ProcessMemoryAmount(footprint: $0.bytes, resident: $0.residentBytes))
    }
    return owners.rows(for: samples, byApp: groupsByApp, limit: limit, adding: +, rankedBy: measure.bytes)
}
