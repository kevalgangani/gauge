import Foundation
import Testing

@testable import GaugeUI

@Suite(.serialized) @MainActor struct SystemSettingsPageTests {
    /// The addresses of macOS 14 and later. A wrong one opens System Settings where it was last.
    @Test(arguments: [
        (SystemSettingsPage.battery, "com.apple.Battery-Settings.extension"),
        (.bluetooth, "com.apple.BluetoothSettings"),
        (.network, "com.apple.Network-Settings.extension"),
        (.sound, "com.apple.Sound-Settings.extension"),
        (.notifications(bundleID: "a.b"), "com.apple.Notifications-Settings.extension?id=a.b"),
        (.notifications(bundleID: nil), "com.apple.Notifications-Settings.extension"),
        (.accessibility, "com.apple.preference.security?Privacy_Accessibility"),
        (.screenRecording, "com.apple.preference.security?Privacy_ScreenCapture"),
        (.audioRecording, "com.apple.preference.security?Privacy_AudioCapture"),
        (.location, "com.apple.preference.security?Privacy_LocationServices"),
        (.pasteboard, "com.apple.preference.security?Privacy_Pasteboard"),
    ])
    func everyPageHasItsAddress(page: SystemSettingsPage, address: String) {
        #expect(page.url?.absoluteString == "x-apple.systempreferences:" + address)
    }

    @Test(arguments: [true, false])
    func aPageThatCannotBeOpenedOpensSystemSettings(canOpen: Bool) {
        let (openURL, openApp) = (SystemSettingsPage.openURL, SystemSettingsPage.openApp)
        defer { (SystemSettingsPage.openURL, SystemSettingsPage.openApp) = (openURL, openApp) }
        var opened: [String] = []
        SystemSettingsPage.openURL = {
            opened.append($0.absoluteString)
            return canOpen
        }
        SystemSettingsPage.openApp = { opened.append($0) }
        SystemSettingsPage.bluetooth.open()
        let page = "x-apple.systempreferences:com.apple.BluetoothSettings"
        #expect(opened == (canOpen ? [page] : [page, "com.apple.systempreferences"]))
    }
}
