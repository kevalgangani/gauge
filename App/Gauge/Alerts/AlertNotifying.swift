import AppKit
import GaugeCore
import GaugeUI
import OSLog
import UserNotifications

/// Shows alerts and knows whether macOS allows it. `SystemAlertNotifier` in the app; tests use
/// a fake, so that they never show a notification or ask for the permission.
@MainActor
protocol AlertNotifying: AlertPermissionProviding {
    /// Called when the user clicks an alert, also one from before Gauge was opened.
    var onOpen: (@MainActor (AlertTarget) -> Void)? { get set }
    /// Starts hearing about clicks. It asks for nothing.
    func start()
    /// Shows `alert`, replacing an earlier one about the same item. Returns false when macOS
    /// didn't take it, as when the user turned Gauge's notifications off.
    func post(_ alert: AlertNotification) async -> Bool
}

/// Shows nothing and never asks; for the app as the host of its unit tests.
@MainActor
final class SilentAlertNotifier: AlertNotifying {
    var onOpen: (@MainActor (AlertTarget) -> Void)?
    func start() {}
    func post(_ alert: AlertNotification) async -> Bool { false }
    func permissionStatus() async -> AlertPermissionStatus { .notAsked }
    func requestPermission() async -> AlertPermissionStatus { .notAsked }
    func openNotificationSettings() {}
}

/// Shows alerts as macOS notifications through `UserNotifications`.
@MainActor
final class SystemAlertNotifier: NSObject, AlertNotifying {
    var onOpen: (@MainActor (AlertTarget) -> Void)?

    private let center = UNUserNotificationCenter.current()
    private nonisolated static let logger = Log.logger(category: "alerts")

    func start() {
        center.delegate = self
    }

    func post(_ alert: AlertNotification) async -> Bool {
        guard await permissionStatus() == .allowed else {
            Self.logger.info("An alert is due, but notifications aren't allowed")
            return false
        }
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = .default
        content.userInfo = alert.target.userInfo
        // One per item: a newer alert takes the place of the last one in Notification Center.
        let request = UNNotificationRequest(
            identifier: "alert.\(alert.target.itemID)", content: content, trigger: nil)
        do {
            try await center.add(request)
            return true
        } catch {
            Self.logger.error("Couldn't show an alert: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    // MARK: - Permission

    func permissionStatus() async -> AlertPermissionStatus {
        Self.status(await center.notificationSettings().authorizationStatus)
    }

    func requestPermission() async -> AlertPermissionStatus {
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            // Also thrown when the user refuses; the status says which it is.
            Self.logger.notice("Notifications weren't allowed: \(String(describing: error), privacy: .public)")
        }
        return await permissionStatus()
    }

    nonisolated static func status(_ status: UNAuthorizationStatus) -> AlertPermissionStatus {
        switch status {
        case .notDetermined: .notAsked
        case .denied: .refused
        default: .allowed
        }
    }

    func openNotificationSettings() {
        guard let url = Self.settingsURL(bundleID: Bundle.main.bundleIdentifier), NSWorkspace.shared.open(url)
        else { return Self.logger.error("Couldn't open Notifications settings") }
    }

    /// Gauge's page in System Settings → Notifications, or the whole pane without a `bundleID`.
    nonisolated static func settingsURL(bundleID: String?) -> URL? {
        let pane = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        return URL(string: bundleID.map { "\(pane)?id=\($0)" } ?? pane)
    }
}

extension SystemAlertNotifier: UNUserNotificationCenterDelegate {
    // The callback forms: macOS may call these off the main thread, and it wants its answer
    // where it called.

    /// Shows an alert also while Gauge is in front, as when Settings is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
            let target = AlertTarget(userInfo: response.notification.request.content.userInfo)
        {
            Task { @MainActor in self.onOpen?(target) }
        }
        completionHandler()
    }
}
