import Foundation
import GaugeCore
import SwiftUI
import SystemKit
import os

/// A reader for previews that makes up plausible, repeatable readings, or fails every
/// read when `fails` is set.
private final class PreviewSensorReader: SensorReading {
    private struct PreviewError: Error {}

    private static let origin = ContinuousClock.now

    private let dieCount: Int
    private let fanCount: Int
    private let fails: Bool
    private let reads = OSAllocatedUnfairLock(initialState: 0)

    init(dieCount: Int = 4, fanCount: Int = 2, fails: Bool = false) {
        self.dieCount = dieCount
        self.fanCount = fanCount
        self.fails = fails
    }

    func inventory() -> SensorInventory { SensorInventory(hasTemperatures: true, fanCount: fanCount) }

    func read(includeAll: Bool) throws -> SensorSnapshot {
        guard !fails else { throw PreviewError() }
        let tick = reads.withLock { count in
            defer { count += 1 }
            return count
        }
        let wave = sin(Double(tick) / 6)
        let dies = (0..<dieCount).map { index in
            Self.sensor("CPU Die \(index + 1)", .cpu, 52 + 8 * wave + Double(index % 3))
        }
        let others = [
            Self.sensor("SoC Sensor 1", .soc, 44 + 4 * wave), Self.sensor("SSD 1", .storage, 36),
            Self.sensor("Battery", .battery, 33.5),
        ]
        let fans = (0..<fanCount).map { index in
            FanReading(index: index, rpm: 2400 + 900 * wave + Double(index * 150), minimumRPM: 1350, maximumRPM: 5777)
        }
        return SensorSnapshot(sensors: dies + others, fans: fans, timestamp: Self.origin + .seconds(tick))
    }

    private static func sensor(_ label: String, _ category: SensorCategory, _ celsius: Double) -> Sensor {
        Sensor(id: "preview:\(label)", rawKey: label, source: .hid, label: label, category: category, celsius: celsius)
    }
}

/// The Sensors dropdown fed by a ``PreviewSensorReader`` until it has some history.
private struct SensorsDetailPreview: View {
    let model: SensorsModel
    private let inventory: SensorInventory
    private let sampleCount: Int
    /// A throwaway suite, so previews never read or write the real settings.
    let preferences = SensorsPreferences(
        defaults: UserDefaults(suiteName: "preview.sensors.\(UUID())") ?? .standard)

    init(reader: PreviewSensorReader, sampleCount: Int = 60) {
        self.sampleCount = sampleCount
        model = SensorsModel(reader: reader)
        inventory = reader.inventory()
        model.includeAll = true
    }

    var body: some View {
        SensorsDetailView(
            model: model, preferences: preferences, temperatureUnit: { .celsius }, inventory: inventory,
            customization: nil
        )
        .task {
            for _ in 0..<sampleCount {
                await model.sample()
            }
        }
    }
}

#Preview("Normal, light") { SensorsDetailPreview(reader: PreviewSensorReader()).preferredColorScheme(.light) }

#Preview("Normal, dark") { SensorsDetailPreview(reader: PreviewSensorReader()).preferredColorScheme(.dark) }

#Preview("Unavailable") { SensorsDetailPreview(reader: PreviewSensorReader(fails: true)) }

#Preview("Fanless") { SensorsDetailPreview(reader: PreviewSensorReader(fanCount: 0)) }

#Preview("Many sensors") { SensorsDetailPreview(reader: PreviewSensorReader(dieCount: 16)) }

#Preview("Loading") { SensorsDetailPreview(reader: PreviewSensorReader(), sampleCount: 0) }
