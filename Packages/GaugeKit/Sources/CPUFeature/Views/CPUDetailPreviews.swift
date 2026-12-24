import Foundation
import SwiftUI
import SystemKit
import os

/// A reader for previews that makes up plausible, repeatable load for `coreCount` cores,
/// or fails every read when `fails` is set.
private final class PreviewCPUReader: CPUReading {
    private struct PreviewError: Error {}

    private static let origin = ContinuousClock.now
    private static let processNames = ["Xcode", "WindowServer", "Safari", "Music", "mds_stores", "Finder"]

    private let coreCount: Int
    private let fails: Bool
    private let reads = OSAllocatedUnfairLock(initialState: 0)

    init(coreCount: Int, fails: Bool = false) {
        self.coreCount = coreCount
        self.fails = fails
    }

    func read(includeProcesses: Bool) throws -> CPUSnapshot {
        guard !fails else { throw PreviewError() }
        let tick = reads.withLock { count in
            defer { count += 1 }
            return count
        }
        let cores = (0..<coreCount).map { core in
            // Cumulative ticks: 100 per second per core, busy share varying by core and time.
            let busyShare = 0.25 + 0.2 * sin(Double(tick) / 4 + Double(core))
            let busy = UInt32(Double(tick) * 100 * max(busyShare, 0.02))
            return CPUTicks(user: busy * 3 / 4, system: busy / 4, idle: UInt32(tick * 100) - busy, nice: 0)
        }
        let processes =
            includeProcesses
            ? Self.processNames.enumerated().map { index, name in
                ProcessCPUTime(
                    pid: Int32(index + 1), startedAt: 1, name: name,
                    cpuTimeNanos: UInt64(tick) * 1_400_000_000 / UInt64(index * index + 1))
            } : []
        return CPUSnapshot(cores: cores, processes: processes, timestamp: Self.origin + .seconds(tick))
    }
}

/// The CPU dropdown fed by a ``PreviewCPUReader`` until it has some history.
private struct CPUDetailPreview: View {
    let model: CPUModel
    private let sampleCount: Int
    /// A throwaway suite, so previews never read or write the real settings.
    let preferences = CPUPreferences(defaults: UserDefaults(suiteName: "preview.cpu.\(UUID())") ?? .standard)

    /// - Parameter sampleCount: How many samples to take; 0 leaves the dropdown in its loading state.
    init(topology: CPUTopology, fails: Bool = false, sampleCount: Int = 60) {
        self.sampleCount = sampleCount
        model = CPUModel(
            reader: PreviewCPUReader(coreCount: topology.coreCount, fails: fails), topology: topology)
        model.includeProcesses = true
    }

    var body: some View {
        CPUDetailView(model: model, preferences: preferences)
            .task {
                for _ in 0..<sampleCount {
                    await model.sample()
                }
            }
    }
}

private let maxTopology = CPUTopology(
    chipName: "Apple M4 Max", kinds: [(.efficiency, 4), (.performance, 10)])
private let ungroupedTopology = CPUTopology(chipName: "Apple Silicon", kinds: [(.unknown, 8)])

#Preview("14 cores, light") { CPUDetailPreview(topology: maxTopology).preferredColorScheme(.light) }

#Preview("14 cores, dark") { CPUDetailPreview(topology: maxTopology).preferredColorScheme(.dark) }

#Preview("8 cores, no efficiency group, light") {
    CPUDetailPreview(topology: ungroupedTopology).preferredColorScheme(.light)
}

#Preview("8 cores, no efficiency group, dark") {
    CPUDetailPreview(topology: ungroupedTopology).preferredColorScheme(.dark)
}

#Preview("Unavailable, light") { CPUDetailPreview(topology: maxTopology, fails: true).preferredColorScheme(.light) }

#Preview("Unavailable, dark") { CPUDetailPreview(topology: maxTopology, fails: true).preferredColorScheme(.dark) }

#Preview("Loading, light") { CPUDetailPreview(topology: maxTopology, sampleCount: 0).preferredColorScheme(.light) }

#Preview("Loading, dark") { CPUDetailPreview(topology: maxTopology, sampleCount: 0).preferredColorScheme(.dark) }
