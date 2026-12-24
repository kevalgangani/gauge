import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import BatteryFeature

/// A reader that keeps returning `snapshot` for `count` reads.
private func repeating(_ snapshot: BatterySnapshot, count: Int = 1_000, hasBattery: Bool = true)
    -> FakeBatteryReader
{
    FakeBatteryReader(Array(repeating: .success(snapshot), count: count), hasBattery: hasBattery)
}

@Suite(.serialized) @MainActor struct BatteryMonitorTests {
    @Test func contributesOneBatteryItem() throws {
        let monitor = BatteryMonitor(reader: FakeBatteryReader([], hasBattery: true))
        #expect(BatteryMonitor.id == "battery")
        #expect(BatteryMonitor.symbolName == "gauge.battery.full")
        // Resolved from the module's string catalog, not the app's.
        #expect(String(localized: BatteryMonitor.displayName) == "Battery")
        #expect(monitor.isAvailable)
        let item = try #require(monitor.menuBarItems.first)
        #expect(monitor.menuBarItems.map(\.id) == ["battery"])
        #expect(item.supportedStyles == MenuBarStyle.standard)
        #expect(item.defaultEnabled)
        #expect(String(localized: item.summary) == "Battery charge.")
        #expect(
            item.warningRule
                == WarningRule(
                    comparison: .below, range: 0.05...0.5, step: 0.05, defaultThreshold: 0.2, defaultEnabled: true,
                    margin: 0.02))
        #expect(item.formatThreshold(0.2) == Formatters.percent(0.2))
    }

    /// Bluetooth devices are a module of their own, so a Mac without a battery has no Battery.
    @Test func aMacWithoutABatteryHasNoBatteryModule() {
        let monitor = BatteryMonitor(reader: FakeBatteryReader([], hasBattery: false))
        #expect(!monitor.isAvailable)
        #expect(monitor.menuBarItems.isEmpty)
    }

    @Test func theDevicesSectionPointsAtBluetooth() {
        let monitor = BatteryMonitor(reader: FakeBatteryReader([]))
        #expect(monitor.relatedModules == [RelatedModule(sectionID: "devices", featureID: "bluetooth")])
    }

    @Test func readingShowsChargeAsValueAndFraction() async {
        let monitor = BatteryMonitor(reader: repeating(batterySnapshot(charge: 0.8, state: .discharging)))
        await monitor.model.sample()
        let reading = BatteryMonitor.menuBarReading(monitor.model)
        #expect(reading.valueText == Formatters.percent(0.8))
        #expect(reading.fraction == 0.8)
        #expect(reading.warningValue == 0.8)
        #expect(reading.history == [0.8])
        #expect(reading.historyRange == 0...1)
    }

    @Test func noWarningWhileOnACPower() async throws {
        let rule = try #require(BatteryMonitor(reader: FakeBatteryReader([])).menuBarItems.first?.warningRule)
        for state in [ChargingState.charging, .notCharging, .charged] {
            let monitor = BatteryMonitor(reader: repeating(batterySnapshot(charge: 0.15, state: state)))
            await monitor.model.sample()
            let reading = BatteryMonitor.menuBarReading(monitor.model)
            #expect(reading.warningValue == nil)
            // Plugged in is a normal state, not a missing reading: it ends the warning.
            #expect(!reading.warningApplies)
            #expect(!rule.isTriggered(value: reading.warningValue, threshold: 0.2, enabled: true))
        }
    }

    @Test func lowBatteryOnBatteryTriggersDefaultRule() async throws {
        let monitor = BatteryMonitor(reader: repeating(batterySnapshot(charge: 0.15, state: .discharging)))
        await monitor.model.sample()
        let rule = try #require(monitor.menuBarItems.first?.warningRule)
        let reading = BatteryMonitor.menuBarReading(monitor.model)
        #expect(reading.warningApplies)
        #expect(rule.isTriggered(value: reading.warningValue, threshold: 0.2, enabled: true))
    }

    @Test func readingIsUnavailableUntilFirstSample() throws {
        let monitor = BatteryMonitor(reader: FakeBatteryReader([]))
        let item = try #require(monitor.menuBarItems.first)
        #expect(
            item.reading()
                == MenuBarReading(
                    valueText: nil, fraction: nil, history: [], warningValue: nil,
                    reservedValueTexts: [Formatters.percent(1)]))
    }

    /// As in every module: two failed reads before a pause and two after it aren't four in a row.
    @Test func aPauseStartsTheCountOfFailedReadsAgain() async {
        let monitor = BatteryMonitor(reader: repeating(batterySnapshot(), count: 1))
        await monitor.model.sample()
        for _ in 0..<2 {
            for _ in 0..<2 {
                await monitor.model.sample()
                #expect(monitor.model.status == .stale)
            }
            monitor.resetBaseline()
        }
        for _ in 0..<3 { await monitor.model.sample() }
        #expect(monitor.model.status == .unavailable)
    }

    @Test func openBatterySettingsItem() {
        let monitor = BatteryMonitor(reader: FakeBatteryReader([]))
        #expect(monitor.menuItems.map(\.id) == ["batterySettings"])
        #expect(String(localized: monitor.menuItems[0].title) == "Open Battery Settings")
    }

    @Test func startSamplesImmediatelyAndStopCancels() async {
        let reader = repeating(batterySnapshot())
        let monitor = BatteryMonitor(reader: reader)
        let sampler = Sampler(interval: .milliseconds(10))
        var ticks = 0
        let probe = sampler.subscribe { ticks += 1 }

        monitor.start(sampler: sampler)
        #expect(await waitUntil { monitor.model.status == .ok })
        sampler.start()
        #expect(await waitUntil { reader.readCount >= 2 })

        monitor.stop()
        // A read started before `stop()` may still land; let a few passes drain it.
        var before = ticks
        #expect(await waitUntil { ticks >= before + 2 })
        let reads = reader.readCount
        before = ticks
        #expect(await waitUntil { ticks >= before + 2 })
        sampler.stop()
        #expect(reader.readCount == reads)
        probe.cancel()
    }

    /// The live buffer keeps 600 samples for the dropdown; the menu bar draws the last 300.
    @Test func theMenuBarDrawsTheLast300OfTheLiveSamples() async {
        let model = BatteryModel(reader: repeating(batterySnapshot()))
        for _ in 0..<700 { await model.sample() }
        #expect(model.history.count == 600)
        #expect(BatteryMonitor.menuBarReading(model).history.count == 300)
    }

    @Test func detailDidOpenSamplesNow() async {
        let reader = repeating(batterySnapshot())
        let monitor = BatteryMonitor(reader: reader)
        monitor.detailDidOpen()
        #expect(await waitUntil { reader.readCount == 1 && reader.maximumCapacityReadCount == 1 })
        monitor.detailDidClose()
    }
}
