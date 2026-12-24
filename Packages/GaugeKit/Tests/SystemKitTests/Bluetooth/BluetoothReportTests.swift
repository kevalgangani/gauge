import Foundation
import Testing

@testable import SystemKit

@Suite struct BluetoothReportTests {
    private func devices(_ json: String) -> [BluetoothReport.Device] {
        BluetoothReport.devices(in: Data(json.utf8)).sorted { $0.name < $1.name }
    }

    @Test func aDeviceHasItsAddressKindAndLevels() {
        let report = """
            {"SPBluetoothDataType": [{
              "device_connected": [{"Buds": {
                "device_address": "00:81:2A:9C:7C:07", "device_minorType": "Headphones",
                "device_batteryLevelLeft": "61%", "device_batteryLevelRight": " 7 %", "device_batteryLevelCase": "101%"
              }}],
              "device_not_connected": [{"Mouse": {"device_minorType": "Mouse", "device_batteryLevelMain": "50"}}]
            }]}
            """
        #expect(
            devices(report) == [
                BluetoothReport.Device(
                    name: "Buds", address: "00:81:2a:9c:7c:07", isConnected: true, minorType: "Headphones", left: 0.61,
                    right: 0.07),
                BluetoothReport.Device(name: "Mouse", address: nil, isConnected: false, minorType: "Mouse"),
            ])
    }

    /// The percent sign stands where the Mac's language puts it: before the number in Turkish.
    @Test func aLevelIsReadWhereverThePercentSignStands() {
        let report = """
            {"SPBluetoothDataType": [{"device_connected": [{"Buds": {
              "device_batteryLevelLeft": "%61", "device_batteryLevelRight": "7\u{a0}%",
              "device_batteryLevelCase": "%101"
            }}]}]}
            """
        let buds = BluetoothReport.Device(
            name: "Buds", address: nil, isConnected: true, minorType: nil, left: 0.61, right: 0.07)
        #expect(devices(report) == [buds])
    }

    /// One odd entry must not hide the others.
    @Test func whatIsNoDeviceIsLeftOut() {
        let report = """
            {"SPBluetoothDataType": [
              {"controller_properties": {}},
              {"device_connected": [{"Odd": "text"}, {"Keyboard": {"device_address": "A-B"}}],
               "device_not_connected": 3}
            ]}
            """
        #expect(devices(report).map(\.name) == ["Keyboard"])
        #expect(devices("not json").isEmpty && devices("[]").isEmpty && devices("{}").isEmpty)
    }
}
