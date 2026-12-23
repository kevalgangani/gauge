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

    @Test func defaultSectionsAreTodaysTilesInTodaysOrder() {
        #expect(BatteryDropdown.sections.map(\.id) == ["graph", "health", "power", "energy", "devices", "apps"])
        let order = BatteryDropdown.sections.map(\.id)
        #expect(
            BatteryDetailView.visibleTiles(showsEnergy: true, hasApps: true, order: order)
                == [.history, .health, .power, .energy, .apps])
        #expect(
            BatteryDetailView.visibleTiles(showsEnergy: false, hasApps: false, order: order)
                == [.history, .health, .power])
    }

    @Test func hiddenSectionsAreLeftOutAndOrderIsKept() {
        #expect(
            BatteryDetailView.visibleTiles(
                showsEnergy: true, hasApps: false, order: ["devices", "power", "apps"])
                == [.power])
    }
}
