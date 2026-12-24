import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit

@testable import GPUFeature

/// GPU's module on a made-up Mac with the readings of the design's boards.
@MainActor
final class SampleGPU {
    let reader: FakeGPUReader
    let monitor: GPUMonitor
    var customization: DropdownCustomization? { monitor.dropdownCustomization }
    private let store = TestDefaults()

    /// With what 1.7.0 `saved`, carried over as the app does at launch.
    init(_ statistics: GPUStatistics = busy(0.17), saved: [String: Any] = [:]) {
        for (key, value) in saved { store.defaults.set(value, forKey: key) }
        SettingsMigration.run(store.defaults)
        reader = FakeGPUReader(statistics)
        monitor = GPUMonitor(
            reader: reader, settings: SettingsStore(defaults: store.defaults), retryDelays: [], wait: { _ in })
    }

    isolated deinit { store.cleanUp() }

    /// Reads it `count` times, busier in between; the last reading is the one it started with.
    func sampled(_ count: Int = 1) async -> SampleGPU {
        let last = reader.statistics
        for index in 0..<count {
            let age = Double(count - 1 - index) / Double(max(count - 1, 1))
            let peaks = 0.13 * exp(-pow((age - 0.72) / 0.07, 2)) + 0.44 * exp(-pow((age - 0.16) / 0.07, 2))
            let share = 0.12 + peaks + 0.02 * sin(age * 90) + 0.05 * max(1 - age * 20, 0)
            reader.statistics = index == count - 1 ? last : Self.busy(share)
            await monitor.model.sample()
        }
        return self
    }

    nonisolated static func busy(
        _ share: Double, renderer: Double? = 0.17, tiler: Double? = 0.09, model: String? = "Apple M4 Max",
        cores: Int? = 32
    ) -> GPUStatistics {
        GPUStatistics(
            deviceUtilization: share, rendererUtilization: renderer, tilerUtilization: tiler, model: model,
            coreCount: cores)
    }
}
