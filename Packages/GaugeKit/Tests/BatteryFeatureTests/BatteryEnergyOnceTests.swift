import GaugeTestSupport
import Testing

@testable import BatteryFeature

/// The picture of the dropdown in Settings reads the apps using energy once.
@Suite @MainActor struct BatteryEnergyOnceTests {
    @Test func readOnceItStopsAfterOneList() async {
        let reader = FakeEnergyReader([
            energySnapshot(at: 0, [1: 0]), energySnapshot(at: 1, [1: 2]), energySnapshot(at: 2, [1: 4]),
        ])
        let model = EnergyModel(reader: reader, firstInterval: .milliseconds(5))
        model.reading.openPreview()
        model.open()
        #expect(await waitUntil { model.hasSample && !model.isOpen })
        await model.sample()
        model.open()
        #expect(!model.isOpen && reader.readCount == 2)
        #expect(model.rows.count == 1)
    }
}
