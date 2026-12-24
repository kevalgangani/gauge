import BluetoothFeature
import Foundation
import SystemKit
import os

/// A device reader returning whatever the test sets, counting report reads.
final class FakeDeviceBatteryReader: DeviceBatteryReading {
    private let state = OSAllocatedUnfairLock(
        initialState: (hid: [HIDAccessoryBattery](), report: Data?.none, reads: 0))

    /// The accessories the next reads return.
    var hid: [HIDAccessoryBattery] {
        get { state.withLock { $0.hid } }
        set { state.withLock { $0.hid = newValue } }
    }

    /// The Bluetooth report the next reads return.
    var reportData: Data? {
        get { state.withLock { $0.report } }
        set { state.withLock { $0.report = newValue } }
    }

    /// How many times the report was read.
    var reportCount: Int { state.withLock { $0.reads } }

    func hidBatteries() -> [HIDAccessoryBattery] { hid }

    func report() async -> Data? {
        state.withLock {
            $0.reads += 1
            return $0.report
        }
    }
}

/// Builds `system_profiler SPBluetoothDataType -json` output listing `connected` devices.
enum BluetoothReportFixture {
    static let mouseAddress = "3c:22:fb:0a:1b:2c"
    static let budsAddress = "a8:91:3d:11:22:33"
    static let mouseName = "Alex's Magic Mouse"
    static let budsName = "Alex's AirPods Pro"

    static func report(connected: [String]) -> Data {
        Data(
            """
            {"SPBluetoothDataType":[{"device_connected":[\(connected.joined(separator: ","))],
              "device_not_connected":[]}]}
            """.utf8)
    }

    static let mouse = #"{"Alex's Magic Mouse":{"device_address":"3C:22:FB:0A:1B:2C","device_minorType":"Mouse"}}"#

    static func buds(left: String = "68%", right: String = "67%") -> String {
        #"{"Alex's AirPods Pro":{"device_address":"A8:91:3D:11:22:33","device_minorType":"Headphones","#
            + #""device_batteryLevelLeft":"\#(left)","device_batteryLevelRight":"\#(right)"}}"#
    }

    static func mouseHID(percent: Int = 50) -> HIDAccessoryBattery {
        HIDAccessoryBattery(address: mouseAddress, product: "", percent: percent)
    }
}
