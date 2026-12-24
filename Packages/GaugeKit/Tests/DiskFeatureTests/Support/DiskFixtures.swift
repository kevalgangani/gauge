import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit

@testable import DiskFeature

private let gigabyte: Int64 = 1_000_000_000

/// Made-up volumes of the sizes on the board: the startup disk, a nearly full external disk and a share.
let boardStartup = Volume(
    id: "/", name: "Macintosh HD", kind: .internal, isStartup: true, totalBytes: 994_700_000_000,
    availableBytes: 382_300_000_000, driveID: 1)
let boardBackup = Volume(
    id: "/Volumes/Backup", name: "Backup", kind: .external, isStartup: false, totalBytes: 2_000 * gigabyte,
    availableBytes: 140 * gigabyte, uuid: "U-BACKUP", driveID: 2)
let boardNAS = Volume(
    id: "/Volumes/Studio NAS", name: "Studio NAS", kind: .network, isStartup: false, totalBytes: 8_000 * gigabyte,
    availableBytes: 2_900 * gigabyte)
let boardArchive = UnmountedVolume(id: "disk9s1", name: "Archive", sizeBytes: 500 * gigabyte, fileSystemKind: "exfat")

/// A Disk feature with what its drawn dropdown and its tests need.
@MainActor struct DiskFixture {
    let store = TestDefaults()
    let settings: SettingsStore
    let monitor: DiskMonitor
    let system: FakeVolumeActions

    /// Bytes read and written in each two seconds: 1.8 MB/s and 344 kB/s, drive 2's share included.
    static let twoSamples: [(read: UInt64, written: UInt64)] = [(0, 0), (3_200_000, 688_000)]

    /// What the drives have counted after each step of `history`, two seconds apart.
    private static func snapshots(
        _ history: [(read: UInt64, written: UInt64)]
    ) -> [Result<DiskActivitySnapshot, any Error>] {
        var read: UInt64 = 0
        var written: UInt64 = 0
        return history.enumerated().map { index, step in
            read += step.read
            written += step.written
            let drives = [drive(1, read: read, written: written), drive(2, read: read / 8, written: 0)]
            return .success(activity(drives, at: index * 2))
        }
    }

    /// A feature that lists `list` and `unmounted`, reading 1.8 MB/s and writing 344 kB/s.
    init(
        _ list: [Volume] = [boardStartup, boardBackup, boardNAS], unmounted: [UnmountedVolume] = [boardArchive],
        failures: [VolumeActionError?] = [], history: [(read: UInt64, written: UInt64)] = DiskFixture.twoSamples
    ) {
        settings = SettingsStore(defaults: store.defaults)
        system = FakeVolumeActions(failures)
        let reader = FakeDiskReader(
            activity: Self.snapshots(history),
            volumes: (0..<8).map {
                .success(VolumesSnapshot(volumes: list, unmounted: unmounted, timestamp: origin + .seconds($0)))
            })
        monitor = DiskMonitor(
            reader: reader, volumeActions: system, notificationCenter: NotificationCenter(), settings: settings,
            preferences: DiskPreferences(defaults: store.defaults))
    }

    /// Reads the volumes and two activity samples, as an open dropdown does.
    func read() async {
        monitor.model.isDetailOpen = true
        await monitor.model.sample()
        await monitor.model.sample()
    }

    var customization: DropdownCustomization { monitor.dropdown }

    /// What VoiceOver reads of `view`.
    func spoken(_ view: some View) async throws -> [String] {
        try await HostedView(view).elements().map(\.spoken).filter { !$0.isEmpty }
    }

    func spoken() async throws -> [String] { try await spoken(monitor.detailView) }
}

/// How many pixels of `view` match `matches`.
@MainActor func pixels(
    of view: some View, matching matches: (_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> Bool
) -> Int {
    let shown = view.background(Color.white)
    guard let image = ViewRenderer.image(of: shown, width: 320, isDark: false) else { return 0 }
    var count = 0
    for x in 0..<image.pixelsWide {
        for y in 0..<image.pixelsHigh {
            guard let color = image.pixelColor(x: x, y: y) else { continue }
            if matches(color.redComponent, color.greenComponent, color.blueComponent) { count += 1 }
        }
    }
    return count
}

/// Polls `condition` on the main actor until it holds or `timeout` passes.
@MainActor func waitUntil(
    timeout: Duration = .seconds(10), _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}
