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
                "device_address": "3C:22:FB:0A:1B:2C", "device_minorType": "Headphones",
                "device_batteryLevelLeft": "61%", "device_batteryLevelRight": " 7 %", "device_batteryLevelCase": "101%"
              }}],
              "device_not_connected": [{"Mouse": {"device_minorType": "Mouse", "device_batteryLevelMain": "50"}}]
            }]}
            """
        #expect(
            devices(report) == [
                BluetoothReport.Device(
                    name: "Buds", address: "3c:22:fb:0a:1b:2c", isConnected: true, minorType: "Headphones", left: 0.61,
                    right: 0.07),
                BluetoothReport.Device(name: "Mouse", address: nil, isConnected: false, minorType: "Mouse"),
            ])
    }

    /// AirPods are headphones on a Mac in another language too. A word nobody knows stays as it is.
    @Test func aKindInTheMacsLanguageIsGivenInEnglish() {
        let words = BluetoothKindWords(table: [
            "xx": ["Headphones": "Hörer", "Mouse": "Maus", "Tablet": "Tafel"], "yy": ["Headphones": "Écouteurs"],
        ])
        let said = ["Hörer", "Maus", "Écouteurs", "Headset", "Tafel"]
        let list = said.map { #"{"\#($0)": {"device_minorType": "\#($0)"}}"# }.joined(separator: ",")
        let report = Data(#"{"SPBluetoothDataType": [{"device_connected": [\#(list)]}]}"#.utf8)
        #expect(
            BluetoothReport.devices(in: report, kindWords: words).map(\.minorType) == [
                "Headphones", "Mouse", "Headphones", "Headset", "Tafel",
            ])
    }

    /// The table stands where Gauge looks for it, with a word for each kind.
    @Test(.tags(.hardware), .enabled(if: !skipHardware)) func macOSHasTheWordsInEveryLanguage() {
        let german = ["Maus", "Tastatur", "Trackpad", "Kopfhörer", "Headset", "Lautsprecher"]
        #expect(
            german.map(BluetoothKindWords.ofMacOS.english) == [
                "Mouse", "Keyboard", "Trackpad", "Headphones", "Headset", "Speaker",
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
