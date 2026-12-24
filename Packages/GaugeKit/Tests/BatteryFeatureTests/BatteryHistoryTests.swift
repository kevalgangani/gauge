import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SystemKit
import Testing

@testable import BatteryFeature

/// A discharging snapshot at `charge` with `watts` flowing into the battery.
private func poweredSnapshot(charge: Double, watts: Double?) -> BatterySnapshot {
    BatterySnapshot(
        charge: charge, state: .discharging, isOnACPower: false, minutesRemaining: nil, condition: .normal,
        maximumCapacity: 0.89, cycleCount: 175, adapter: nil, batteryWatts: watts, temperatureCelsius: nil)
}

/// The values as a dictionary keyed by series, so tests don't depend on their order.
private func byKey(_ values: [HistoryValue]) -> [String: Double] {
    Dictionary(values.map { ($0.seriesKey, $0.value) }, uniquingKeysWith: { _, last in last })
}

@Suite @MainActor struct BatteryHistoryTests {
    /// Starts `monitor` on an idle sampler and waits for its first successful sample.
    private func startAndSample(_ monitor: BatteryMonitor) async {
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        let sampled = await waitUntil { monitor.model.status == .ok }
        #expect(sampled, "The first sample never arrived")
    }

    private func monitor(_ snapshot: BatterySnapshot) -> BatteryMonitor {
        BatteryMonitor(reader: FakeBatteryReader([.success(snapshot)]))
    }

    @Test func historyValuesReportChargeAndSignedPower() async {
        let withPower = monitor(poweredSnapshot(charge: 0.8, watts: -7.5))
        await startAndSample(withPower)
        #expect(byKey(withPower.historyValues()) == ["battery.charge": 0.8, "battery.power": -7.5])
        withPower.stop()

        let withoutPower = monitor(poweredSnapshot(charge: 0.8, watts: nil))
        await startAndSample(withoutPower)
        #expect(byKey(withoutPower.historyValues()) == ["battery.charge": 0.8])
        withoutPower.stop()
    }

    @Test func historyValuesAreEmptyWhileStopped() async {
        let monitor = monitor(poweredSnapshot(charge: 0.8, watts: -7.5))
        #expect(monitor.historyValues().isEmpty)
        await startAndSample(monitor)
        monitor.stop()
        #expect(monitor.historyValues().isEmpty)
    }

    @Test func historyValuesAreEmptyWhenStale() async {
        let monitor = monitor(poweredSnapshot(charge: 0.8, watts: -7.5))
        await startAndSample(monitor)
        #expect(!monitor.historyValues().isEmpty)
        // No new sample since the last call: the same reading is not reported twice.
        #expect(monitor.historyValues().isEmpty)
        monitor.stop()
    }

    @Test func chargeAndPowerAreSeparateCharts() throws {
        let charts = monitor(poweredSnapshot(charge: 0.8, watts: nil)).historyCharts
        #expect(charts.count == 2)
        #expect(charts.map(\.id) == ["battery.charge", "battery.power"])
        let charge = try #require(charts.first)
        #expect(String(localized: charge.title) == "Charge")
        #expect(charge.seriesKeys == ["battery.charge"])
        #expect(charge.scale == .fixed(0...1))
        #expect(charge.format(0.8) == Formatters.percent(0.8))
        let power = try #require(charts.last)
        #expect(String(localized: power.title) == "Power")
        #expect(power.seriesKeys == ["battery.power"])
        #expect(power.scale == .signedPeak(floor: 10))
        #expect(power.format(-7.5).contains("7.5"))
        #expect(power.format(-7.5).contains("W"))
    }
}
