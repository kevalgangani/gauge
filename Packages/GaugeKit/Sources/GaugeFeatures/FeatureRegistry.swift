import BatteryFeature
import BluetoothFeature
import CPUFeature
import ClipboardFeature
import ClockFeature
import CopyTextFeature
import DiskFeature
import Foundation
import GPUFeature
import GaugeCore
import GaugeUI
import HotkeyKit
import KeepAwakeFeature
import MemoryFeature
import NetworkFeature
import SensorsFeature
import SoundFeature
import SwitcherFeature

/// The one list of features the app hosts.
///
/// This module is the only one that imports feature modules, so the app links just
/// `GaugeCore`, `GaugeUI` and `GaugeFeatures`. To add a feature, add its target to
/// this target's dependencies in `Package.swift` and one line to `makeAll()`.
public enum FeatureRegistry {
    /// Carries the settings in `defaults` over to this version, then creates the features. The
    /// app makes them only this way, because they read their settings as they are made.
    @MainActor public static func makeAll(migrating defaults: UserDefaults) -> [any Feature] {
        makeAll(migrating: defaults) { makeAll() }
    }

    @MainActor static func makeAll(
        migrating defaults: UserDefaults, make: () -> [any Feature]
    ) -> [any Feature] {
        SettingsMigration.run(defaults)
        let features = make()
        let settings = SettingsStore(defaults: defaults)
        for feature in features where !type(of: feature).isOnByDefault {
            settings.registerModuleDefault(false, feature.featureID)
        }
        return features
    }

    /// Creates one instance of every feature, in menu bar order.
    @MainActor static func makeAll() -> [any Feature] {
        [
            CPUMonitor(), GPUMonitor(), MemoryMonitor(), SensorsMonitor(), NetworkMonitor(), DiskMonitor(),
            BatteryMonitor(), BluetoothMonitor(), SoundMonitor(), KeepAwakeMonitor(), ClockMonitor(),
        ]
    }

    /// The App Switcher, off until it's turned on in Settings.
    @MainActor public static func makeAppSwitcher() -> any SettingsTool {
        AppSwitcher()
    }

    /// The keys that `tool` answers to beside its shortcuts: those of the App Switcher, which has its own way to
    /// hear them.
    @MainActor public static func ownHotkeys(of tool: any SettingsTool) -> [Hotkey] {
        (tool as? AppSwitcher)?.hotkeys ?? []
    }

    /// Copy Text, off until it's turned on in Settings.
    @MainActor public static func makeCopyText() -> any MenuBarTool { CopyText() }

    /// Clipboard, off until it's turned on in Settings. It keeps what is copied in `directory`, a folder of its own.
    /// With nil, as under unit tests, it reads and saves nothing. Copy Text's reader finds the text in
    /// its pictures, whether or not that tool is on.
    /// `giveBackFocus` closes an open dropdown, gives the focus back to the app before it and returns that app's
    /// process; nil when there is nothing to give back. `openSettings` opens the tool's page in Settings.
    @MainActor public static func makeClipboard(
        directory: URL?, giveBackFocus: @escaping @MainActor () -> pid_t?,
        openSettings: @escaping @MainActor () -> Void
    ) -> any MenuBarTool {
        Clipboard(
            directory: directory, giveBackFocus: giveBackFocus, openSettings: openSettings,
            readText: { try await readText(in: $0) },
            readTextNow: { try await readText(in: $0, priority: .userInitiated) })
    }

    /// The text in the picture `file`, for Clipboard. Its `priority` is low unless the user waits for it. `program` is
    /// this one; tests have their own.
    static func readText(
        in file: URL, priority: QualityOfService = .background, program: URL? = Bundle.main.executableURL
    ) async throws -> String? {
        try await TextReadingHelper.text(in: file, priority: priority, program: program)
    }

    /// In a process that was started only to read the text in a picture, or to make one small: does so and ends it.
    public static func helpIfAsked() {
        TextReadingHelper.runIfAsked()
        Clipboard.makePictureSmallIfAsked()
    }
}
