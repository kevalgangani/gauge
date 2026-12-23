import Foundation
import SystemKit
import Testing

@testable import BluetoothFeature

/// Pins how the Bluetooth report and the accessory readings become device batteries. The
/// reports follow `system_profiler SPBluetoothDataType -json` as recorded on a MacBook.
@MainActor
@Suite struct DeviceBatteryParserTests {
    private static let mouseAddress = "00:81:2a:9c:7c:07"
    private static let budsAddress = "a8:91:3d:11:22:33"

    /// A report listing `connected` and `notConnected` devices, given as JSON objects.
    private func report(connected: [String] = [], notConnected: [String] = []) -> Data {
        let json = """
            {"SPBluetoothDataType":[{"controller_properties":{},
              "device_connected":[\(connected.joined(separator: ","))],
              "device_not_connected":[\(notConnected.joined(separator: ","))]}]}
            """
        return Data(json.utf8)
    }

    private func device(_ name: String, _ fields: String) -> String {
        "{\"\(name)\":{\(fields)}}"
    }

    private var mouse: String {
        device("Keval’s Magic Mouse", "\"device_address\":\"00:81:2A:9C:7C:07\",\"device_minorType\":\"Mouse\"")
    }

    private func airPods(left: String? = "68%", right: String? = "67%", case caseLevel: String? = "61%") -> String {
        var fields = ["\"device_address\":\"A8:91:3D:11:22:33\"", "\"device_minorType\":\"Headphones\""]
        if let left { fields.append("\"device_batteryLevelLeft\":\"\(left)\"") }
        if let right { fields.append("\"device_batteryLevelRight\":\"\(right)\"") }
        if let caseLevel { fields.append("\"device_batteryLevelCase\":\"\(caseLevel)\"") }
        return device("Keval Gangani’s AirPods Pro", fields.joined(separator: ","))
    }

    private let mouseHID = HIDAccessoryBattery(address: mouseAddress, product: "", percent: 50)

    @Test func connectedMouseTakesItsLevelFromHID() throws {
        let devices = DeviceBatteryParser.devices(report: report(connected: [mouse]), hid: [mouseHID])
        let mouse = try #require(devices.first)
        #expect(devices.count == 1)
        #expect(mouse.id == Self.mouseAddress)
        #expect(mouse.name == "Keval’s Magic Mouse")
        #expect(mouse.kind == .mouse)
        #expect(mouse.level == 0.5)
    }

    /// macOS keeps the last levels of AirPods that are back in their case; they are stale.
    @Test func ignoresDisconnectedDevicesEvenWithLevels() {
        #expect(DeviceBatteryParser.devices(report: report(notConnected: [airPods()]), hid: []).isEmpty)
    }

    @Test func airPodsUseTheLowerBud() throws {
        let buds = try #require(DeviceBatteryParser.devices(report: report(connected: [airPods()]), hid: []).first)
        #expect(buds.kind == .headphones)
        #expect(buds.left == 0.68)
        #expect(buds.right == 0.67)
        #expect(buds.caseLevel == 0.61)
        #expect(buds.level == 0.67)
    }

    /// One bud out: the other still drives the level.
    @Test func oneBudIsEnough() throws {
        let buds = try #require(
            DeviceBatteryParser.devices(report: report(connected: [airPods(left: nil)]), hid: []).first)
        #expect(buds.level == 0.67)
    }

    @Test func caseOnlyIsNotPresent() {
        let report = report(connected: [airPods(left: nil, right: nil)])
        #expect(DeviceBatteryParser.devices(report: report, hid: []).isEmpty)
    }

    @Test func deviceWithoutAnyLevelIsSkipped() {
        let speaker = device(
            "JBL CINEMA SB510", "\"device_address\":\"11:22:33:44:55:66\",\"device_minorType\":\"Speaker\"")
        #expect(DeviceBatteryParser.devices(report: report(connected: [speaker]), hid: []).isEmpty)
    }

    @Test func devicesAreKeyedByAddress() {
        let second = device("Magic Mouse", "\"device_address\":\"00:00:00:00:00:02\",\"device_minorType\":\"Mouse\"")
        let first = device("Magic Mouse", "\"device_address\":\"00:00:00:00:00:01\",\"device_minorType\":\"Mouse\"")
        let hid = [
            HIDAccessoryBattery(address: "00:00:00:00:00:01", product: "", percent: 40),
            HIDAccessoryBattery(address: "00:00:00:00:00:02", product: "", percent: 90),
        ]
        let devices = DeviceBatteryParser.devices(report: report(connected: [first, second]), hid: hid)
        #expect(Set(devices.map(\.id)) == ["00:00:00:00:00:01", "00:00:00:00:00:02"])
        #expect(devices.first { $0.id == "00:00:00:00:00:02" }?.level == 0.9)
    }

    /// Without a usable report, accessories still show, named by the driver.
    @Test func unparsableReportYieldsHIDDevicesWithoutNames() throws {
        let keyboard = HIDAccessoryBattery(address: "11:11:11:11:11:11", product: "Magic Keyboard", percent: 80)
        let devices = DeviceBatteryParser.devices(report: Data("x".utf8), hid: [keyboard])
        let device = try #require(devices.first)
        #expect(device.name == "Magic Keyboard")
        #expect(device.kind == .other)
        #expect(device.level == 0.8)
    }

    @Test func missingReportAndNamelessAccessoryGetAGenericName() throws {
        let device = try #require(DeviceBatteryParser.devices(report: nil, hid: [mouseHID]).first)
        #expect(device.name == "Bluetooth Device")
    }

    @Test func kindsFollowTheMinorType() {
        #expect(DeviceKind(minorType: "Mouse") == .mouse)
        #expect(DeviceKind(minorType: "Keyboard") == .keyboard)
        #expect(DeviceKind(minorType: "Trackpad") == .trackpad)
        #expect(DeviceKind(minorType: "Headphones") == .headphones)
        #expect(DeviceKind(minorType: "Headset") == .headphones)
        #expect(DeviceKind(minorType: "Speaker") == .other)
        #expect(DeviceKind(minorType: nil) == .other)
    }

    @Test func devicesAreSortedByName() {
        let keyboard = HIDAccessoryBattery(address: "11:11:11:11:11:11", product: "Magic Keyboard", percent: 80)
        let trackpad = HIDAccessoryBattery(address: "22:22:22:22:22:22", product: "A Trackpad", percent: 80)
        let devices = DeviceBatteryParser.devices(report: nil, hid: [keyboard, trackpad])
        #expect(devices.map(\.name) == ["A Trackpad", "Magic Keyboard"])
    }
}
