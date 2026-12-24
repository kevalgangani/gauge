import Foundation
import GaugeCore
import SwiftUI
import SystemKit
import os

/// A reader for previews that returns a fixed snapshot, slowly changing the charge, or fails
/// every read when `snapshot` is `nil`.
private final class PreviewBatteryReader: BatteryReading {
    private struct PreviewError: Error {}

    private let snapshot: BatterySnapshot?
    private let reads = OSAllocatedUnfairLock(initialState: 0)

    init(_ snapshot: BatterySnapshot?) {
        self.snapshot = snapshot
    }

    func hasBattery() -> Bool { true }

    func read() throws -> BatterySnapshot {
        guard let snapshot else { throw PreviewError() }
        let tick = reads.withLock { count in
            defer { count += 1 }
            return count
        }
        let step = snapshot.state == .charging ? 0.002 : -0.002
        return BatterySnapshot(
            charge: min(max(snapshot.charge + step * Double(tick), 0), 1), state: snapshot.state,
            isOnACPower: snapshot.isOnACPower, minutesRemaining: snapshot.minutesRemaining,
            condition: snapshot.condition, maximumCapacity: snapshot.maximumCapacity,
            cycleCount: snapshot.cycleCount, adapter: snapshot.adapter, batteryWatts: snapshot.batteryWatts,
            temperatureCelsius: snapshot.temperatureCelsius, systemWatts: snapshot.systemWatts,
            currentCapacity: snapshot.currentCapacity, designCapacity: snapshot.designCapacity)
    }
}

/// An energy reader for previews: each process has used energy at a steady rate since an
/// instant in the past.
private struct PreviewEnergyReader: EnergyReading {
    private let start = ContinuousClock.now - .seconds(60)
    private let watts: [(name: String, watts: Double)] = [
        ("Google Chrome", 5.12), ("Xcode", 12.3), ("Finder", 0.07), ("Music", 0.31), ("Spotlight", 0.004),
    ]

    func read() throws -> EnergySnapshot {
        let now = ContinuousClock.now
        let nanoseconds = (now - start) / .nanoseconds(1)
        let processes = watts.enumerated().map { index, process in
            ProcessEnergy(
                pid: Int32(100 + index), startedAt: 1, name: process.name,
                nanojoules: UInt64(process.watts * nanoseconds))
        }
        return EnergySnapshot(processes: processes, timestamp: now)
    }
}

private let charging = BatterySnapshot(
    charge: 0.62, state: .charging, isOnACPower: true, minutesRemaining: 38, condition: .normal,
    maximumCapacity: 0.89, cycleCount: 175, adapter: PowerAdapterDetails(watts: 140, name: "140W USB-C Power Adapter"),
    batteryWatts: 24.6, temperatureCelsius: 31.2, systemWatts: 29.5,
    currentCapacity: 7739, designCapacity: 8694)

private let discharging = BatterySnapshot(
    charge: 0.8, state: .discharging, isOnACPower: false, minutesRemaining: 192, condition: .normal,
    maximumCapacity: 0.89, cycleCount: 175, adapter: nil, batteryWatts: -18.49, temperatureCelsius: 30.5,
    systemWatts: 18.3, currentCapacity: 7739, designCapacity: 8694)

/// The Battery dropdown fed by a ``PreviewBatteryReader`` until it has some history.
private struct BatteryDetailPreview: View {
    let model: BatteryModel
    private let energy = EnergyModel(reader: PreviewEnergyReader())
    private let sampleCount: Int

    /// - Parameter sampleCount: How many samples to take; 0 leaves the dropdown in its loading state.
    init(_ snapshot: BatterySnapshot?, sampleCount: Int = 60) {
        self.sampleCount = sampleCount
        model = BatteryModel(reader: PreviewBatteryReader(snapshot))
    }

    var body: some View {
        BatteryDetailView(model: model, energy: energy, temperatureUnit: { .celsius }, lowChargeLimit: { 0.2 })
            .task {
                if sampleCount > 0 { energy.open() }
                for _ in 0..<sampleCount {
                    await model.sample()
                }
            }
    }
}

#Preview("Charging, light") { BatteryDetailPreview(charging).preferredColorScheme(.light) }

#Preview("Charging, dark") { BatteryDetailPreview(charging).preferredColorScheme(.dark) }

#Preview("Discharging, light") { BatteryDetailPreview(discharging).preferredColorScheme(.light) }

#Preview("Discharging, dark") { BatteryDetailPreview(discharging).preferredColorScheme(.dark) }

#Preview("Unavailable, light") { BatteryDetailPreview(nil).preferredColorScheme(.light) }

#Preview("Unavailable, dark") { BatteryDetailPreview(nil).preferredColorScheme(.dark) }
