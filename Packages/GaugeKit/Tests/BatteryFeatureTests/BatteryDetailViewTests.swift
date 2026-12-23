import Foundation
import GaugeCore
import Testing

@testable import BatteryFeature

@Suite @MainActor struct BatteryDetailViewTests {
    private func view(_ model: BatteryModel) -> BatteryDetailView {
        BatteryDetailView(model: model, temperatureUnit: { .celsius })
    }

    @Test func legendIsEmptyWhileLoading() {
        let view = view(BatteryModel(reader: FakeBatteryReader([])))
        #expect(view.legendValue == "")
        #expect(view.isGraphAvailable)
    }

    @Test func legendShowsTheChargePercent() async {
        let model = BatteryModel(reader: FakeBatteryReader([.success(batterySnapshot(charge: 0.8))]))
        await model.sample()
        #expect(view(model).legendValue == Formatters.percent(0.8))
        #expect(view(model).isGraphAvailable)
    }

    @Test func legendShowsADashWhenUnavailable() async {
        let model = BatteryModel(reader: FakeBatteryReader([.failure(ReadFailure())]))
        await model.sample()
        #expect(view(model).legendValue == "—")
        #expect(!view(model).isGraphAvailable)
    }

    @Test func devicesTileListsConnectedDevices() async {
        let reader = FakeDeviceBatteryReader()
        reader.reportData = BluetoothReportFixture.report(connected: [BluetoothReportFixture.mouse])
        reader.hid = [BluetoothReportFixture.mouseHID()]
        let devices = DeviceBatteryModel(reader: reader, settings: SettingsStore(defaults: Self.emptyDefaults()))
        await devices.refresh(forceReport: true)
        let view = BatteryDetailView(
            model: BatteryModel(reader: FakeBatteryReader([])), devices: devices, temperatureUnit: { .celsius })
        #expect(view.devices.map(\.name) == [BluetoothReportFixture.mouseName])
        #expect(view.devices.map(\.level) == [0.5])
    }

    @Test func defaultSectionsAreTodaysTilesInTodaysOrder() {
        #expect(BatteryDropdown.sections.map(\.id) == ["graph", "health", "power", "energy", "devices", "apps"])
        let order = BatteryDropdown.sections.map(\.id)
        #expect(
            BatteryDetailView.visibleTiles(showsEnergy: true, hasDevices: true, hasApps: true, order: order)
                == [.history, .health, .power, .energy, .devices, .apps])
        #expect(
            BatteryDetailView.visibleTiles(showsEnergy: false, hasDevices: false, hasApps: false, order: order)
                == [.history, .health, .power])
    }

    @Test func hiddenSectionsAreLeftOutAndOrderIsKept() {
        #expect(
            BatteryDetailView.visibleTiles(
                showsEnergy: true, hasDevices: true, hasApps: false, order: ["devices", "power", "apps"])
                == [.devices, .power])
    }

    @Test func devicesTileHiddenWithoutDevices() {
        #expect(view(BatteryModel(reader: FakeBatteryReader([]))).devices.isEmpty)
    }

    private static func emptyDefaults() -> UserDefaults {
        let name = "test.gauge.BatteryDetailViewTests"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
