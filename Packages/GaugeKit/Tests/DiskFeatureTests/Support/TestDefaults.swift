import Foundation
import GaugeCore
import SystemKit
import Testing

@testable import DiskFeature

/// An empty defaults suite named after the calling test (and `variant`, for parameterized tests).
///
/// The name is stable rather than a UUID: macOS keeps a plist for every suite written,
/// even after `removePersistentDomain(forName:)`, so each test reuses one file instead of
/// leaving a new one in ~/Library/Preferences on every run. The domain is cleared first,
/// and callers clear it again with `removePersistentDomain(forName:)` when the test ends.
func testDefaults(
    _ test: String = #function, variant: String = ""
) throws -> (UserDefaults, String) {
    let id = (test + variant).filter { $0.isLetter || $0.isNumber }
    let name = "test.gauge.DiskFeatureTests.\(id)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defaults.removePersistentDomain(forName: name)
    return (defaults, name)
}

/// A Disk feature with its settings and options in an empty defaults suite named after the
/// calling test, observing mounts on `notificationCenter`. It ejects and mounts nothing.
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
