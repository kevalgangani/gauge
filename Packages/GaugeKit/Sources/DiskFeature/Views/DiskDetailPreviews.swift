import SwiftUI
import SystemKit
import os

/// Pretends to eject and mount: nothing happens to a disk, and every other attempt fails.
private struct PreviewVolumeActions: VolumeActing {
    private let attempts = OSAllocatedUnfairLock(initialState: 0)

    func unmount(mountPoint: String, ejectingDisk: Bool) async throws(VolumeActionError) {
        try? await Task.sleep(for: .seconds(2))
        let attempt = attempts.withLock { count in
            defer { count += 1 }
            return count
        }
        if attempt.isMultiple(of: 2) { throw .inUse(pid: nil, mountPoint: mountPoint) }
    }

    func mount(bsdName: String) async throws(VolumeActionError) {
        try? await Task.sleep(for: .seconds(2))
        throw .locked
    }
}

/// A reader for previews that makes up plausible, repeatable activity and returns a fixed
/// volume list, or fails every read when `fails` is set.
private final class PreviewDiskReader: DiskReading {
    private struct PreviewError: Error {}

    private static let origin = ContinuousClock.now
    private static let megabyte: Double = 1_000_000

    private let volumes: [Volume]
    private let fails: Bool
    private let reads = OSAllocatedUnfairLock(initialState: 0)

    init(volumes: [Volume], fails: Bool = false) {
        self.volumes = volumes
        self.fails = fails
    }

    func readActivity() throws -> DiskActivitySnapshot {
        guard !fails else { throw PreviewError() }
        let tick = reads.withLock { count in
            defer { count += 1 }
            return count
        }
        // Cumulative bytes: a slowly varying read rate and bursty writes.
        let read = (0..<tick).reduce(0.0) { $0 + Self.megabyte * (20 + 15 * sin(Double($1) / 5)) }
        let written = (0..<tick).reduce(0.0) { $0 + Self.megabyte * ($1 % 7 == 0 ? 40 : 3) }
        let drive = BlockDriveCounters(
            id: 1, bytesRead: UInt64(read), bytesWritten: UInt64(written), location: .internal, bsdName: "disk0")
        return DiskActivitySnapshot(drives: [drive], timestamp: Self.origin + .seconds(tick))
    }

    func readVolumes() throws -> VolumesSnapshot {
        guard !fails else { throw PreviewError() }
        let spare = UnmountedVolume(id: "disk6s1", name: "Spare", sizeBytes: 128_000_000_000, fileSystemKind: "exfat")
        return VolumesSnapshot(volumes: volumes, unmounted: [spare], timestamp: Self.origin)
    }

    func readStartupVolume() throws -> VolumesSnapshot {
        guard !fails else { throw PreviewError() }
        return VolumesSnapshot(volumes: volumes.filter(\.isStartup), timestamp: Self.origin)
    }
}

private let gigabyte: Int64 = 1_000_000_000

private let typicalVolumes = [
    Volume(
        id: "/", name: "Macintosh HD", kind: .internal, isStartup: true, totalBytes: 494 * gigabyte,
        availableBytes: 124 * gigabyte, driveID: 1),
    Volume(
        id: "/Volumes/SD", name: "SD Card", kind: .external, isStartup: false, totalBytes: 64 * gigabyte,
        availableBytes: 20 * gigabyte, isRemovable: true),
    Volume(
        id: "/Volumes/Backup", name: "Backup", kind: .external, isStartup: false, totalBytes: 2_000 * gigabyte,
        availableBytes: 820 * gigabyte),
    Volume(
        id: "/Volumes/Xcode", name: "Xcode", kind: .diskImage, isStartup: false, totalBytes: 12 * gigabyte,
        availableBytes: 1 * gigabyte),
    Volume(
        id: "/Volumes/Share", name: "Share", kind: .network, isStartup: false, totalBytes: 8_000 * gigabyte,
        availableBytes: 5_100 * gigabyte),
]

private let manyVolumes =
    typicalVolumes
    + (1...12).map { index in
        Volume(
            id: "/Volumes/Archive \(index)", name: "A Rather Long Archive Volume Name \(index)", kind: .external,
            isStartup: false, totalBytes: Int64(index) * 250 * gigabyte, availableBytes: Int64(index) * 40 * gigabyte)
    }

/// The Disk dropdown fed by a ``PreviewDiskReader`` until it has some history.
private struct DiskDetailPreview: View {
    let model: DiskModel
    private let actions: DiskActions
    private let sampleCount: Int
    private let activityMode: DiskActivityMode
    private let sectionOptions: DiskSections.Options

    init(
        volumes: [Volume] = typicalVolumes, fails: Bool = false, sampleCount: Int = 60,
        activityMode: DiskActivityMode = .total, sectionOptions: DiskSections.Options = .standard
    ) {
        self.activityMode = activityMode
        self.sectionOptions = sectionOptions
        self.sampleCount = sampleCount
        model = DiskModel(reader: PreviewDiskReader(volumes: volumes, fails: fails))
        actions = DiskActions(model: model, system: PreviewVolumeActions())
        model.isDetailOpen = true
    }

    var body: some View {
        DiskDetailView(model: model, actions: actions, activityMode: activityMode, sectionOptions: sectionOptions)
            .task {
                for _ in 0..<sampleCount {
                    await model.sample()
                }
            }
    }
}

#Preview("Normal, light") { DiskDetailPreview().preferredColorScheme(.light) }

#Preview("Normal, dark") { DiskDetailPreview().preferredColorScheme(.dark) }

#Preview("Per disk, every section") {
    DiskDetailPreview(
        activityMode: .perDisk,
        sectionOptions: DiskSections.Options(showsRemovable: true, showsNetwork: true, showsNotMounted: true))
}

#Preview("Unavailable") { DiskDetailPreview(fails: true) }

#Preview("Loading") { DiskDetailPreview(sampleCount: 0) }

#Preview("Many volumes, small screen") { DiskDetailPreview(volumes: manyVolumes).frame(height: 600) }
