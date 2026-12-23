import AppKit
import GaugeCore
import GaugeUI
import Testing

@testable import BluetoothFeature

/// Pins "AirPods as one item": the earbuds over the case, only for AirPods with a case level.
@Suite @MainActor struct AirPodsAsOneItemTests {
    private let pro = DeviceBattery(
        id: "a8:91:3d:11:22:33", name: "AirPods Pro", kind: .headphones, left: 0.8, right: 0.75, caseLevel: 0.4)

    private func reading(_ device: DeviceBattery?, asOne: Bool, kind: DeviceKind = .headphones, name: String? = nil)
        -> MenuBarReading
    {
        DeviceMenuBarItems.reading(device, kind: kind, name: name ?? device?.name ?? "AirPods", airPodsAsOne: asOne)
    }

    @Test func offShowsTheLowerEarbud() {
        let r = reading(pro, asOne: false)
        #expect(r.pair == nil)
        #expect(r.valueText == Formatters.percent(0.75))
    }

    @Test func onShowsEarbudsOverCase() throws {
        let r = reading(pro, asOne: true)
        let pair = try #require(r.pair)
        #expect(pair.top.symbol == "airpodspro")
        #expect(pair.top.valueText == Formatters.percent(0.75))
        #expect(pair.bottom.symbol == "airpodspro.chargingcase.wireless")
        #expect(pair.bottom.valueText == Formatters.percent(0.4))
        // The lower earbud still drives the warning.
        #expect(r.warningValue == 0.75)
        #expect(
            MenuBarLabel.accessibilityValueText(for: r)
                == "Earbuds \(Formatters.percent(0.75)), case \(Formatters.percent(0.4))")
    }

    @Test func plainAirPodsUseTheirOwnCase() throws {
        let buds = DeviceBattery(id: "x", name: "AirPods", kind: .headphones, left: 0.5, right: 0.6, caseLevel: 0.9)
        let pair = try #require(reading(buds, asOne: true).pair)
        #expect(pair.top.symbol == "airpods")
        #expect(pair.bottom.symbol == "airpods.chargingcase.wireless")
    }

    @Test func unknownCaseFallsBackToOneValue() {
        let noCase = DeviceBattery(id: "x", name: "AirPods Pro", kind: .headphones, left: 0.8, right: 0.75)
        #expect(reading(noCase, asOne: true).pair == nil)
        #expect(reading(nil, asOne: true).pair == nil)
    }

    @Test func otherHeadphonesAreUnchanged() {
        let beats = DeviceBattery(id: "x", name: "Beats Fit Pro", kind: .headphones, left: 0.8, caseLevel: 0.4)
        #expect(reading(beats, asOne: true).pair == nil)
    }

    @Test func caseSymbolsExist() {
        for name in ["airpodspro.chargingcase.wireless", "airpods.chargingcase.wireless"] {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil)
        }
    }
}
