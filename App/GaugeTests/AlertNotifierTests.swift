import Foundation
import GaugeCore
import GaugeUI
import Testing
import UserNotifications

@testable import Gauge

/// Pins what notifications carry and how macOS's answers are read. Nothing here talks to
/// macOS's notification centre.
@MainActor
@Suite struct AlertNotifierTests {
    /// Gauge as the host of its unit tests shows nothing and asks for nothing.
    @Test func theTestHostHasASilentNotifier() async {
        let notifier = AppDelegate.makeAlertNotifier()
        #expect(notifier is SilentAlertNotifier)
        #expect(await notifier.requestPermission() == .notAsked)
        let alert = AlertNotification(target: AlertTarget(featureID: "cpu", itemID: "cpu"), title: "", body: "")
        #expect(await !notifier.post(alert))
    }

    @Test func aTargetSurvivesTheNotification() {
        let target = AlertTarget(featureID: "disk", itemID: "disk.volume.U-1")
        #expect(target.userInfo == ["feature": "disk", "item": "disk.volume.U-1"])
        #expect(AlertTarget(userInfo: target.userInfo) == target)
        #expect(AlertTarget(userInfo: ["feature": "disk"]) == nil)
        #expect(AlertTarget(userInfo: [:]) == nil)
    }

    @Test func readsMacOSsPermission() {
        #expect(SystemAlertNotifier.status(.notDetermined) == .notAsked)
        #expect(SystemAlertNotifier.status(.denied) == .refused)
        #expect(SystemAlertNotifier.status(.authorized) == .allowed)
        #expect(SystemAlertNotifier.status(.provisional) == .allowed)
    }

    @Test func opensGaugesPageInNotificationSettings() {
        #expect(
            SystemAlertNotifier.settingsURL(bundleID: "a.b")?.absoluteString
                == "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=a.b")
        #expect(
            SystemAlertNotifier.settingsURL(bundleID: nil)?.absoluteString
                == "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
    }
}
