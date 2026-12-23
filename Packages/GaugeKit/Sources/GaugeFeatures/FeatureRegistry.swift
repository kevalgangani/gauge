import BatteryFeature
import CPUFeature
import DiskFeature
import GaugeUI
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
    /// Creates one instance of every feature, in menu bar order.
    @MainActor public static func makeAll() -> [any Feature] {
        [
            CPUMonitor(), MemoryMonitor(), SensorsMonitor(), NetworkMonitor(), DiskMonitor(), BatteryMonitor(),
            SoundMonitor(), KeepAwakeMonitor(),
        ]
    }

    /// The App Switcher, off until it's turned on in Settings.
    @MainActor public static func makeAppSwitcher() -> any SettingsTool {
        AppSwitcher()
    }
}
