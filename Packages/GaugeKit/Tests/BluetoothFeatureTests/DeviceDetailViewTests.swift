import Foundation
import Testing

@testable import BluetoothFeature

@Suite @MainActor struct DeviceDetailViewTests {
    @Test func budRowsListLeftRightCase() throws {
        let buds = try #require(
            DeviceBattery(id: "a", name: "AirPods", kind: .headphones, left: 0.68, right: 0.67, caseLevel: 0.61))
        let rows = DeviceDetailView.rows(buds)
        #expect(rows.map { $0.label.map { String(localized: $0) } } == ["Left", "Right", "Case"])
        #expect(rows.map(\.level) == [0.68, 0.67, 0.61])
    }

    @Test func mouseHasOneRowWithoutALabel() throws {
        let mouse = try #require(DeviceBattery(id: "m", name: "Magic Mouse", kind: .mouse, main: 0.5))
        let rows = DeviceDetailView.rows(mouse)
        #expect(rows.count == 1)
        #expect(rows.first?.label == nil)
        #expect(rows.first?.level == 0.5)
    }
}
