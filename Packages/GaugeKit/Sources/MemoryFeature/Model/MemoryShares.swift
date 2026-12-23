/// Memory split into whole percentages that always add up.
///
/// Rounded one by one, App, Wired and Compressed can add up to 63 under a header saying 62%.
/// Here they are rounded together: they add up to the header's rounded percentage used, and to
/// 100 with `free`.
struct MemoryShares: Equatable {
    let app: Int
    let wired: Int
    let compressed: Int
    let free: Int

    /// The memory used, as the header rounds it.
    var used: Int { app + wired + compressed }

    /// The shares of `usage`; `nil` when physical memory is unknown.
    init?(_ usage: MemoryUsage) {
        guard usage.physicalBytes > 0 else { return nil }
        let used = Int((usage.usedFraction * 100).rounded(.toNearestOrEven))
        // Parts that add up to more than physical memory are scaled down to fit.
        let whole = Double(max(usage.physicalBytes, usage.usedBytes))
        let exact = [usage.usedAppBytes, usage.wiredBytes, usage.compressedBytes].map { Double($0) / whole * 100 }
        var parts = exact.map { Int($0) }
        // The points lost by rounding down go to the parts that lost the most.
        let missing = max(used - parts.reduce(0, +), 0)
        let mostCutFirst = exact.indices.sorted {
            (exact[$0] - Double(parts[$0]), $1) > (exact[$1] - Double(parts[$1]), $0)
        }
        for index in mostCutFirst.prefix(missing) { parts[index] += 1 }
        (app, wired, compressed, free) = (parts[0], parts[1], parts[2], 100 - used)
    }
}
