import GaugeUI
import SwiftUI

/// What used memory is made of, in the order and colours the ring, the graph and the breakdown share.
enum MemoryPart: CaseIterable {
    case app, wired, compressed

    /// The part's name and colour.
    var well: DropdownColorWell {
        switch self {
        case .app: MemoryDropdown.app
        case .wired: MemoryDropdown.wired
        case .compressed: MemoryDropdown.compressed
        }
    }

    /// The part's memory. With inactive memory counted as free, App is only its active part, so the
    /// parts add up to memory used.
    func bytes(of usage: MemoryUsage) -> UInt64 {
        switch self {
        case .app: usage.usedAppBytes
        case .wired: usage.wiredBytes
        case .compressed: usage.compressedBytes
        }
    }

    /// The parts' shares of physical memory, for the ring and the breakdown's bar. Parts that add up
    /// to more than physical memory are scaled down to fit. Empty when physical memory is unknown.
    static func shares(of usage: MemoryUsage, palette: DropdownPalette) -> [RingPart] {
        guard usage.physicalBytes > 0 else { return [] }
        let total = allCases.reduce(0) { $0 + $1.bytes(of: usage) }
        let whole = Double(max(usage.physicalBytes, total))
        return allCases.map {
            RingPart(fraction: Double($0.bytes(of: usage)) / whole, color: palette.color($0.well))
        }
    }

    /// The graph's bands, bottom to top.
    static func series(for history: [MemoryUsage], palette: DropdownPalette) -> [ChartSeries] {
        allCases.map { part in
            ChartSeries(
                id: part.well.id, color: palette.color(part.well), label: part.well.title,
                values: history.map { $0.fraction(of: part.bytes(of: $0)) })
        }
    }
}
