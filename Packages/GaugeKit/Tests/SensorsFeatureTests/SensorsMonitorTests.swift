import Foundation
import GaugeCore
import GaugeUI
import Testing
import os

@testable import SensorsFeature

/// Counts sampler ticks so tests can wait for whole passes instead of fixed sleeps.
@MainActor private final class TickCounter {
    var ticks = 0
}

/// Polls `condition` on the main actor until it holds or `timeout` passes.
@MainActor private func waitUntil(
    timeout: Duration = .seconds(10), _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}

@Suite @MainActor final class SensorsMonitorTests {
    /// Suites handed out by this test's helpers; cleared when the test's suite instance goes away.
    private var suiteNames: [String] = []

    isolated deinit {
        for name in suiteNames { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
    }

    private func makeMonitor(
        _ reader: FakeSensorReader, unit: @escaping @Sendable () -> TemperatureUnit = { .celsius },
        _ test: String = #function
    ) throws -> SensorsMonitor {
        let (defaults, name) = try testDefaults(test)
        suiteNames.append(name)
        return SensorsMonitor(
            reader: reader, preferences: SensorsPreferences(defaults: defaults), temperatureUnit: unit)
    }

    private func item(_ id: String, of monitor: SensorsMonitor) throws -> MenuBarItem {
        try #require(monitor.menuBarItems.first { $0.id == id })
    }

    @Test func contributesTemperatureAndFansItems() throws {
        let monitor = try makeMonitor(FakeSensorReader(inventory: SensorInventory(hasTemperatures: true, fanCount: 2)))
        #expect(SensorsMonitor.id == "sensors")
        #expect(SensorsMonitor.symbolName == "gauge.temperature")
        #expect(String(localized: SensorsMonitor.displayName) == "Sensors")
        #expect(monitor.isAvailable)
        #expect(monitor.menuBarItems.map(\.id) == ["temperature", "fans"])
        #expect(monitor.menuBarItems.allSatisfy { $0.supportedStyles == MenuBarStyle.standard })
        let temperature = try item("temperature", of: monitor)
        #expect(
            temperature.warningRule
                == WarningRule(
                    comparison: .above, range: 60...105, step: 1, defaultThreshold: 95, defaultEnabled: true,
                    margin: 3))
        #expect(temperature.defaultEnabled)
        #expect(temperature.symbolName == "gauge.temperature")
        #expect(String(localized: temperature.caption) == "Temp")
        #expect(String(localized: temperature.summary) == "The hottest CPU, GPU or SoC sensor.")
        let fans = try item("fans", of: monitor)
        #expect(
            fans.warningRule
                == WarningRule(
                    comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: false,
                    margin: 0.05))
        #expect(!fans.defaultEnabled)
        #expect(fans.symbolName == "gauge.fans")
        #expect(fans.formatThreshold(0.9) == Formatters.percent(0.9))
        #expect(String(localized: fans.summary) == "The speed of the fastest fan.")
    }

    @Test func fanlessMacHasNoFansItem() throws {
        let monitor = try makeMonitor(FakeSensorReader(inventory: SensorInventory(hasTemperatures: true, fanCount: 0)))
        #expect(monitor.menuBarItems.map(\.id) == ["temperature"])
    }

    @Test func unavailableWithoutAnySensors() throws {
        let monitor = try makeMonitor(FakeSensorReader(inventory: SensorInventory(hasTemperatures: false, fanCount: 0)))
        #expect(!monitor.isAvailable)
        #expect(monitor.menuBarItems.map(\.id) == ["temperature"])
    }

    @Test func fansAloneMakeTheFeatureAvailable() throws {
        let monitor = try makeMonitor(FakeSensorReader(inventory: SensorInventory(hasTemperatures: false, fanCount: 1)))
        #expect(monitor.isAvailable)
    }

    @Test func temperatureFractionUsesFixedRange() {
        #expect(SensorsMonitor.temperatureFraction(celsius: 20) == 0)
        #expect(SensorsMonitor.temperatureFraction(celsius: 62.5) == 0.5)
        #expect(SensorsMonitor.temperatureFraction(celsius: 105) == 1)
        #expect(SensorsMonitor.temperatureFraction(celsius: 10) == 0)
        #expect(SensorsMonitor.temperatureFraction(celsius: 120) == 1)
    }

    @Test func temperatureReadingUsesTheUnit() async throws {
        let reader = FakeSensorReader([.success(snapshot(sensors: [cpuSensor(52)], at: 0))])
        let monitor = try makeMonitor(reader, unit: { .fahrenheit })
        await monitor.model.sample()
        let reading = try item("temperature", of: monitor).reading()
        #expect(reading.valueText == Formatters.temperature(celsius: 52, unit: .fahrenheit))
        #expect(reading.reservedValueTexts == [Formatters.temperature(celsius: 100, unit: .fahrenheit)])
        #expect(reading.warningValue == 52)
        #expect(reading.historyRange == 20...105)
        #expect(reading.history == [52])
        #expect(reading.fraction == SensorsMonitor.temperatureFraction(celsius: 52))
        #expect(
            SensorsMonitor.temperatureReading(monitor.model, unit: .celsius).valueText
                == Formatters.temperature(celsius: 52, unit: .celsius))
    }

    /// The °C/°F switch reloads the menu bar, which reads `menuBarItems` again: the item
    /// must pick up the new unit then, so its threshold labels follow it.
    @Test func menuBarItemsReadTheUnitOnEveryAccess() throws {
        let unit = OSAllocatedUnfairLock(initialState: TemperatureUnit.celsius)
        let monitor = try makeMonitor(FakeSensorReader(), unit: { unit.withLock { $0 } })
        #expect(
            try item("temperature", of: monitor).formatThreshold(95)
                == Formatters.temperature(celsius: 95, unit: .celsius))

        unit.withLock { $0 = .fahrenheit }
        let item = try item("temperature", of: monitor)
        #expect(item.formatThreshold(95) == Formatters.temperature(celsius: 95, unit: .fahrenheit))
    }

    @Test func readingsAreUnavailableBeforeData() throws {
        let monitor = try makeMonitor(FakeSensorReader())
        for item in monitor.menuBarItems {
            let reading = item.reading()
            #expect(reading.valueText == nil)
            #expect(reading.fraction == nil)
            #expect(reading.warningValue == nil)
        }
    }

    @Test func fansReadingIsFastestFan() async throws {
        let fans = [fan(0, rpm: 2000), fan(1, rpm: 4000)]
        let monitor = try makeMonitor(FakeSensorReader([.success(snapshot(fans: fans, at: 0))]))
        await monitor.model.sample()
        let reading = try item("fans", of: monitor).reading()
        #expect(reading.valueText == SensorFormat.rpm(4000))
        #expect(reading.fraction == fanFraction(fans[1]))
        #expect(reading.warningValue == fanFraction(fans[1]))
        #expect(reading.history == [4000])
        #expect(reading.historyRange == 0...5777)
    }

    @Test func detailVisibilityTogglesIncludeAll() async throws {
        let reader = FakeSensorReader()
        let monitor = try makeMonitor(reader)
        #expect(!monitor.model.includeAll)
        monitor.detailDidOpen()
        #expect(monitor.model.includeAll)
        // Opening the dropdown samples right away.
        #expect(await waitUntil { reader.includeAllRequests == [true] })
        monitor.detailDidClose()
        #expect(!monitor.model.includeAll)
    }

    /// Temperature and Fans each open the same dropdown from their own popover. Closing one
    /// while the other is open must keep the full read running.
    @Test func includeAllStaysOnWhileEitherDropdownIsOpen() throws {
        let monitor = try makeMonitor(FakeSensorReader())
        monitor.detailDidOpen()
        monitor.detailDidOpen()
        monitor.detailDidClose()
        #expect(monitor.model.includeAll)
        monitor.detailDidClose()
        #expect(!monitor.model.includeAll)
        // An unmatched close (for example after a status item is removed) doesn't go below zero.
        monitor.detailDidClose()
        monitor.detailDidOpen()
        #expect(monitor.model.includeAll)
    }

    /// The live buffers keep 600 samples for the dropdown; the menu bar draws the last 300.
    @Test func theMenuBarDrawsTheLast300OfTheLiveSamples() async {
        let reads = (0..<700).map { second -> Result<SensorSnapshot, any Error> in
            .success(snapshot(sensors: [cpuSensor(50)], fans: [fan(0, rpm: 2_000)], at: second))
        }
        let model = SensorsModel(reader: FakeSensorReader(reads))
        for _ in reads { await model.sample() }
        #expect(model.history.count == 600 && model.fanHistory.count == 600)
        #expect(model.fanSamples(index: 0).count == 600)
        #expect(SensorsMonitor.temperatureReading(model, unit: .celsius).history.count == 300)
        #expect(SensorsMonitor.fansReading(model).history.count == 300)
    }

    @Test func startSamplesOnTicksAndStopUnsubscribes() async throws {
        let reader = FakeSensorReader()
        let monitor = try makeMonitor(reader)
        let sampler = Sampler(interval: .milliseconds(10))
        let counter = TickCounter()
        let probe = sampler.subscribe { counter.ticks += 1 }

        monitor.start(sampler: sampler)
        sampler.start()
        #expect(await waitUntil { reader.readCount >= 2 })

        monitor.stop()
        // A read started before `stop()` may still land; let a few passes drain it.
        var ticks = counter.ticks
        #expect(await waitUntil { counter.ticks >= ticks + 3 })
        let reads = reader.readCount
        ticks = counter.ticks
        #expect(await waitUntil { counter.ticks >= ticks + 3 })
        sampler.stop()
        #expect(reader.readCount == reads)
        probe.cancel()
    }
}
