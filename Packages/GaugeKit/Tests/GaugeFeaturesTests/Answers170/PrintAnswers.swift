import Foundation
import GaugeCore
import GaugeUI
import SystemKit
import Testing

@testable import BatteryFeature
@testable import CPUFeature
@testable import DiskFeature
@testable import GaugeFeatures
@testable import SensorsFeature

// Not part of this package's tests: answers.sh compiles it against the code of 1.7.0.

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

private struct OneMouse: DeviceBatteryReading {
    func hidBatteries() -> [HIDAccessoryBattery] {
        [HIDAccessoryBattery(address: "aa-bb-cc-dd-ee-ff", product: "Magic Mouse", percent: 50)]
    }
    func report() async -> Data? { nil }
}

/// Prints what 1.7.0 shows each ``UserOf170``, on the same pretended Mac as `MenuBarOf170Tests`.
@Suite(.serialized) @MainActor struct PrintAnswers {
    @Test(arguments: UserOf170.allCases)
    func answer(user: UserOf170) async throws {
        let name = FileManager.default.temporaryDirectory.appending(path: "gauge-170-\(UUID())").path()
        let defaults = try #require(UserDefaults(suiteName: name))
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(atPath: name + ".plist")
        }
        for (key, value) in user.settings(from: try SavedSettings.from170()) { defaults.set(value, forKey: key) }
        let settings = SettingsStore(defaults: defaults)
        let preferences = CPUPreferences(defaults: defaults)
        let disk = DiskMonitor(
            reader: TwoDisks(), volumeActions: SystemVolumeActions(), notificationCenter: NotificationCenter(),
            settings: settings, preferences: DiskPreferences(defaults: defaults))
        await disk.model.refreshVolumeList()
        let battery = BatteryMonitor(
            reader: SteadyBattery(), deviceReader: OneMouse(), settings: settings,
            preferences: BatteryPreferences(defaults: defaults))
        await battery.devices.refresh(forceReport: true)
        let pretended: [any Feature] = [
            CPUMonitor(reader: NoCPU(), gpuReader: SteadyGPU(), preferences: preferences, settings: settings),
            SensorsMonitor(
                reader: SilentSensors(fanCount: 2), preferences: SensorsPreferences(defaults: defaults),
                settings: settings),
            disk, battery,
        ]
        let features = FeatureRegistry.makeAll().map { real in
            pretended.first { $0.featureID == real.featureID } ?? real
        }
        // "Show cores" was a switch of its own beside the section's.
        let lines = MenuBarDescription.lines(
            features: features, settings: settings, ignoring: preferences.showCores ? [] : ["cores"])
        print(
            (["ANSWER         .\(user.rawValue): ["] + lines.map { "ANSWER             \"\($0)\"," } + [
                "ANSWER         ],"
            ]).joined(separator: "\n"))
    }
}
