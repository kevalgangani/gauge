import Foundation
import GaugeCore
import SystemKit

// Every file of these tests can use the settings in memory without an import of its own.
@_exported import struct GaugeTestSupport.TestDefaults
@_exported import func GaugeTestSupport.testDefaults

@testable import DiskFeature

/// A Disk feature with settings and options of its own, observing mounts on `notificationCenter`.
/// It ejects and mounts nothing.
@MainActor func diskMonitor(
    reader: any DiskReading, volumeActions: any VolumeActing = FakeVolumeActions(),
    notificationCenter: NotificationCenter = NotificationCenter(),
    _ test: String = #function, variant: String = ""
) throws -> DiskMonitor {
    let (defaults, _) = try testDefaults(test, variant: variant)
    return DiskMonitor(
        reader: reader, volumeActions: volumeActions, notificationCenter: notificationCenter,
        settings: SettingsStore(defaults: defaults), preferences: DiskPreferences(defaults: defaults))
}
