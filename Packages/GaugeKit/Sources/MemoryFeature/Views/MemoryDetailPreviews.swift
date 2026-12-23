import Foundation
import SwiftUI
import SystemKit
import os

/// A reader for previews that makes up plausible, repeatable memory use, or fails every
/// read when `fails` is set.
private final class PreviewMemoryReader: MemoryReading {
    private struct PreviewError: Error {}

    private static let origin = ContinuousClock.now
    private static let pageSize: UInt64 = 16_384
    private static let physicalPages: UInt64 = 1_048_576
    private static let processNames = ["Xcode", "Safari", "WindowServer", "Music", "mds_stores", "Finder"]

    private let pressure: MemoryPressure
    private let hasSwap: Bool
    private let fails: Bool
    private let reads = OSAllocatedUnfairLock(initialState: 0)

    init(pressure: MemoryPressure = .normal, hasSwap: Bool = true, fails: Bool = false) {
        self.pressure = pressure
        self.hasSwap = hasSwap
        self.fails = fails
    }

    func read(includeProcesses: Bool) throws -> MemorySnapshot {
        guard !fails else { throw PreviewError() }
        let tick = reads.withLock { count in
            defer { count += 1 }
            return count
        }
        let load = pressure == .critical ? 0.35 : 0.15
        let compressorShare = load + 0.05 * sin(Double(tick) / 5)
        let statistics = VMStatistics(
            pageSize: Self.pageSize, freePages: 100_000, wiredPages: 160_000, internalPages: 400_000,
            externalPages: 150_000, purgeablePages: 30_000,
            compressorPages: UInt64(Double(Self.physicalPages) * compressorShare))
        let processes =
            includeProcesses
            ? Self.processNames.enumerated().map { index, name in
                ProcessMemoryFootprint(
                    pid: Int32(index + 1), name: name, bytes: UInt64(3 << 30) / UInt64(index * index + 1))
            } : []
        return MemorySnapshot(
            statistics: statistics, physicalBytes: Self.physicalPages * Self.pageSize,
            swap: hasSwap ? SwapUsage(totalBytes: 4 << 30, usedBytes: 1_500 << 20) : nil, pressure: pressure,
            processes: processes, timestamp: Self.origin + .seconds(tick))
    }
}

/// The Memory dropdown fed by a ``PreviewMemoryReader`` until it has some history.
private struct MemoryDetailPreview: View {
    let model: MemoryModel
    private let preferences = MemoryPreferences(defaults: UserDefaults(suiteName: "preview.memory") ?? .standard)
    private let sampleCount = 60

    init(pressure: MemoryPressure = .normal, hasSwap: Bool = true, fails: Bool = false) {
        model = MemoryModel(reader: PreviewMemoryReader(pressure: pressure, hasSwap: hasSwap, fails: fails))
        model.includeProcesses = true
    }

    var body: some View {
        MemoryDetailView(model: model, preferences: preferences, customization: nil)
            .task {
                for _ in 0..<sampleCount {
                    await model.sample()
                }
            }
    }
}

#Preview("Normal, light") { MemoryDetailPreview().preferredColorScheme(.light) }

#Preview("Normal, dark") { MemoryDetailPreview().preferredColorScheme(.dark) }

#Preview("Critical, light") { MemoryDetailPreview(pressure: .critical).preferredColorScheme(.light) }

#Preview("Critical, dark") { MemoryDetailPreview(pressure: .critical).preferredColorScheme(.dark) }

#Preview("Unavailable, light") { MemoryDetailPreview(fails: true).preferredColorScheme(.light) }

#Preview("Unavailable, dark") { MemoryDetailPreview(fails: true).preferredColorScheme(.dark) }

#Preview("No swap, light") { MemoryDetailPreview(hasSwap: false).preferredColorScheme(.light) }

#Preview("No swap, dark") { MemoryDetailPreview(hasSwap: false).preferredColorScheme(.dark) }
