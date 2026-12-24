import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI

@testable import CPUFeature
@testable import SystemKit

/// CPU's module on a made-up Mac with the readings of the design's boards: 24% in all, 8% of it
/// system, and an app with helpers at the top of the list.
@MainActor
final class SampleCPU {
    /// Its efficiency cores are 42% busy, its performance cores 17%.
    nonisolated static let grouped = CPUTopology(
        chipName: "Apple M4 Max", kinds: [(.efficiency, 4), (.performance, 10)])
    nonisolated static let ungrouped = CPUTopology(chipName: "Apple Silicon", kinds: [(.unknown, 4)])

    /// The load of each core in the latest sample, in kernel order.
    nonisolated static let coreLoads = [
        0.62, 0.48, 0.34, 0.24, 0.41, 0.33, 0.27, 0.22, 0.16, 0.12, 0.08, 0.05, 0.03, 0.03,
    ]

    let preferences: CPUPreferences
    let monitor: CPUMonitor
    var customization: DropdownCustomization? { monitor.dropdownCustomization }
    let defaults: UserDefaults
    private let store = TestDefaults()

    /// With what 1.7.0 `saved`, carried over as the app does at launch.
    init(
        topology: CPUTopology = grouped, results: [Result<CPUSnapshot, any Error>] = history(of: 2),
        saved: [String: Any] = [:]
    ) {
        defaults = store.defaults
        for (key, value) in saved { store.defaults.set(value, forKey: key) }
        SettingsMigration.run(store.defaults)
        preferences = CPUPreferences(defaults: store.defaults)
        monitor = CPUMonitor(
            reader: FakeCPUReader(results), topology: topology, preferences: preferences,
            settings: SettingsStore(defaults: store.defaults))
        monitor.model.includeProcesses = true
    }

    isolated deinit { store.cleanUp() }

    /// Takes `count` samples; the first is only a baseline.
    func sampled(_ count: Int = 2) async -> SampleCPU {
        for _ in 0..<count { await monitor.model.sample() }
        return self
    }

    /// What VoiceOver reads of the GPU's line in ``dropdown(gpu:open:)``.
    nonisolated static let gpuLine = "GPU, 17%"

    /// The dropdown as the app shows it, with the GPU's line when the GPU has a `gpu` reading.
    func dropdown(gpu: String? = "17%", open: @escaping @MainActor (FeatureID) -> Void = { _ in }) -> some View {
        monitor.detailView.environment(
            \.relatedModules,
            RelatedModulesAction(
                summary: { id in
                    gpu.flatMap { id == "gpu" ? RelatedSummary(title: "GPU", symbolName: "gauge.gpu", value: $0) : nil }
                }, open: open))
    }

    // MARK: Readings

    /// `count` snapshots two seconds apart that end with the boards' readings, busier in between.
    nonisolated static func history(of count: Int) -> [Result<CPUSnapshot, any Error>] {
        let start = ContinuousClock.now
        var cores = coreLoads.map { _ in CPUTicks(user: 0, system: 0, idle: 0, nice: 0) }
        return (0..<count).map { index in
            let age = Double(count - 1 - index) / Double(max(count - 1, 1))
            for (core, load) in coreLoads.enumerated() {
                let busy = min(load * activity(age), 1) * 10_000
                cores[core].system += UInt32((busy / 3).rounded())
                cores[core].user += UInt32((busy * 2 / 3).rounded())
                cores[core].idle += UInt32((10_000 - busy).rounded())
            }
            return .success(
                CPUSnapshot(
                    cores: cores, processes: processes(after: index), owners: owners,
                    timestamp: start + .seconds(2 * index), loadAverage: loadAverage(age),
                    bootTime: Date(timeIntervalSinceNow: -(4 * 86_400 + 18 * 3_600 + 12 * 60 + 30))))
        }
    }

    /// How much busier than now the Mac was; `age` runs from 1 for the first sample to 0.
    private nonisolated static func activity(_ age: Double) -> Double {
        let peaks = 2.6 * exp(-pow((age - 0.72) / 0.07, 2)) + 2.9 * exp(-pow((age - 0.4) / 0.06, 2))
        return 1 + (age == 0 ? 0 : peaks + 0.18 * sin(age * 61) + 0.1 * sin(age * 143))
    }

    private nonisolated static func loadAverage(_ age: Double) -> LoadAverage {
        LoadAverage(
            oneMinute: 2.07 + 6 * exp(-pow((age - 0.65) / 0.1, 2)) * min(age * 20, 1),
            fiveMinutes: 2.56 + 2 * exp(-pow((age - 0.55) / 0.16, 2)) * min(age * 20, 1),
            fifteenMinutes: 2.81 + 0.6 * exp(-pow((age - 0.4) / 0.3, 2)) * min(age * 20, 1))
    }

    /// A process of `app`, using this share of one core.
    private struct Process {
        let app: String
        let name: String
        let share: Double

        init(_ app: String, _ name: String, _ share: Double) {
            (self.app, self.name, self.share) = (app, name, share)
        }
    }

    private nonisolated static let running = [
        Process("Xcode", "swift-frontend", 0.613), Process("Xcode", "Xcode", 0.521),
        Process("Xcode", "SourceKitService", 0.203), Process("Xcode", "clangd", 0.05),
        Process("Xcode", "lldb-rpc-server", 0.033), Process("Safari", "Safari", 0.386),
        Process("Photos", "Photos", 0.213), Process("Music", "Music", 0.064), Process("Mail", "Mail", 0.021),
        Process("Notes", "Notes", 0.004),
    ]

    private nonisolated static func path(_ app: String) -> String {
        ["Xcode", "Safari"].contains(app) ? "/Applications/\(app).app" : "/System/Applications/\(app).app"
    }

    private nonisolated static func processes(after samples: Int) -> [ProcessCPUTime] {
        running.enumerated().map { index, process in
            ProcessCPUTime(
                pid: Int32(index + 1), startedAt: 1, name: process.name,
                cpuTimeNanos: UInt64(process.share * 2e9) * UInt64(samples))
        }
    }

    private nonisolated static let owners: ProcessOwners = {
        var processes: [Int32: ProcessOwners.Process] = [:]
        var apps: [String: ProcessOwners.App] = [:]
        for (index, process) in running.enumerated() {
            let identity = ProcessIdentity(pid: Int32(index + 1), startedAt: 1)
            let path = path(process.app)
            processes[identity.pid] = ProcessOwners.Process(
                identity: identity, executablePath: nil, appPath: path, mayQuit: true)
            if process.name == process.app {
                apps[path] = ProcessOwners.App(
                    name: process.app, mainPIDs: [identity.pid], showTargets: [identity], quitTargets: [identity])
            }
        }
        return ProcessOwners(processes: processes, apps: apps)
    }()
}
