import AppKit
import Foundation
import GaugeCore
import SwiftUI
import Testing
import os

@testable import SensorsFeature

@Suite @MainActor final class SensorsDetailViewTests {

    private let locale = Locale(identifier: "en_US")

    private func makePreferences(_ test: String = #function) throws -> SensorsPreferences {
        let (defaults, _) = try testDefaults(test)
        return SensorsPreferences(defaults: defaults)
    }

    @Test func contextNamesTheHottestSensor() {
        #expect(SensorsDetailView.context(hottest: cpuSensor(60, label: "CPU Die 4")) == "Hottest: CPU Die 4")
        #expect(SensorsDetailView.context(hottest: nil) == nil)
    }

    @Test func showAllTitleCountsSensors() {
        #expect(SensorsDetailView.showAllTitle(count: 23) == "Show all 23 sensors")
    }

    @Test func fanRangeTextShowsMinAndMax() {
        #expect(SensorsFansTile.rangeText(fan(0, rpm: 2000), locale: locale) == "1,350 rpm – 5,777 rpm")
    }

    @Test func detailViewRendersWithFakeData() async throws {
        let sensors = [cpuSensor(52), cpuSensor(55, label: "CPU Die 2")]
        let normal = SensorsModel(
            reader: FakeSensorReader([.success(snapshot(sensors: sensors, fans: [fan(0, rpm: 2000)], at: 0))]))
        await normal.sample()
        let unavailable = SensorsModel(reader: FakeSensorReader([.failure(ReadFailure())]))
        await unavailable.sample()
        let loading = SensorsModel(reader: FakeSensorReader())
        for model in [normal, unavailable, loading] {
            let view = SensorsDetailView(
                model: model, preferences: try makePreferences(), temperatureUnit: { .celsius })
            #expect(ImageRenderer(content: view).nsImage != nil)
        }
    }

    @Test func settingsRowsRender() throws {
        let view = SensorsSettingsView(preferences: try makePreferences())
        #expect(ImageRenderer(content: VStack { view }).nsImage != nil)
    }

    @Test func monitorProvidesDetailAndSettingsViews() throws {
        let monitor = SensorsMonitor(
            reader: FakeSensorReader(), preferences: try makePreferences(), temperatureUnit: { .celsius })
        #expect(monitor.settingsView != nil)
        #expect(ImageRenderer(content: monitor.detailView).nsImage != nil)
    }

    /// The popover is built once per status item, so the view must read the unit on
    /// every render rather than keep the one it was built with.
    @Test func openDropdownFollowsTheUnit() async throws {
        let model = SensorsModel(reader: FakeSensorReader([.success(snapshot(sensors: [cpuSensor(100)], at: 0))]))
        await model.sample()
        let unit = OSAllocatedUnfairLock(initialState: TemperatureUnit.celsius)
        let view = SensorsDetailView(
            model: model, preferences: try makePreferences(), temperatureUnit: { unit.withLock { $0 } })
        #expect(view.headerParts?.unit == "°C")
        #expect(view.legendValue == Formatters.temperature(celsius: 100, unit: .celsius))

        unit.withLock { $0 = .fahrenheit }
        #expect(view.headerParts?.unit == "°F")
        #expect(view.legendValue == Formatters.temperature(celsius: 100, unit: .fahrenheit))
    }

    @Test func noHottestSensorShowsADashNotASpinner() async throws {
        let battery = Sensor(
            id: "hid:gas gauge battery", rawKey: "gas gauge battery", source: .hid, label: "Battery",
            category: .battery, celsius: 34)
        let model = SensorsModel(reader: FakeSensorReader([.success(snapshot(sensors: [battery], at: 0))]))
        await model.sample()
        let view = SensorsDetailView(model: model, preferences: try makePreferences(), temperatureUnit: { .celsius })
        #expect(view.headerParts == nil)
        #expect(!view.isLoading)
        #expect(view.legendValue == "—")
    }
}
