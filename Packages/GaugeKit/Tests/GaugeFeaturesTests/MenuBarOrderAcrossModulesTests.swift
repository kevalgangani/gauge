import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SystemKit
import Testing

@testable import BatteryFeature
@testable import BluetoothFeature
@testable import CPUFeature
@testable import GPUFeature
@testable import GaugeFeatures
@testable import MemoryFeature

private struct NoCPU: CPUReading {
    struct Failure: Error {}
    func read(includeProcesses: Bool) throws -> CPUSnapshot { throw Failure() }
}

private struct SteadyGPU: GPUReading {
    func read() -> GPUStatistics? {
        GPUStatistics(
            deviceUtilization: 0, rendererUtilization: nil, tilerUtilization: nil, model: nil, coreCount: nil)
    }
}

private struct SteadyBattery: BatteryReading {
    struct Failure: Error {}
    func hasBattery() -> Bool { true }
    func read() throws -> BatterySnapshot { throw Failure() }
}

private struct NoDevices: DeviceBatteryReading {
    func hidBatteries() -> [HIDAccessoryBattery] { [] }
    func report() async -> Data? { nil }
}

/// Splitting modules must not move anyone's menu bar items: until the user arranges them, they
/// follow the order of the modules.
@Suite @MainActor struct MenuBarOrderAcrossModulesTests {
    @Test func anUnarrangedMenuBarKeepsTheOrderOf170() {
        let store = TestDefaults()
        defer { store.cleanUp() }
        let settings = SettingsStore(defaults: store.defaults)
        settings.knownDevices = [
            "aa": KnownDevice(name: "Magic Mouse", kind: "mouse"),
            "bb": KnownDevice(name: "Trackpad", kind: "trackpad"),
        ]
        for id in ["cpu.load", "cpu.gpu", "memory.pages", "battery.device.aa", "battery.device.bb"] {
            settings.setEnabled(true, itemID: id)
        }
        let features: [any Feature] = [
            CPUMonitor(reader: NoCPU(), preferences: CPUPreferences(defaults: store.defaults), settings: settings),
            GPUMonitor(reader: SteadyGPU(), settings: settings),
            MemoryMonitor(),
            BatteryMonitor(
                reader: SteadyBattery(), settings: settings,
                preferences: BatteryPreferences(defaults: store.defaults)),
            BluetoothMonitor(
                reader: NoDevices(), settings: settings,
                preferences: BluetoothPreferences(defaults: store.defaults)),
        ]
        // In the order the app registers them.
        let registered = FeatureRegistry.makeAll().map(\.featureID)
        let inOrder = features.sorted {
            (registered.firstIndex(of: $0.featureID) ?? .max) < (registered.firstIndex(of: $1.featureID) ?? .max)
        }
        #expect(
            MenuBarLayout.instances(features: inOrder, settings: settings).map(\.id) == [
                "cpu", "cpu.load", "cpu.gpu", "memory", "memory.pages", "battery", "battery.device.aa",
                "battery.device.bb",
            ])
    }
}
