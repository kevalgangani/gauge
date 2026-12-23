import Observation

/// Whether macOS lets Gauge show notifications.
public enum AlertPermissionStatus: Sendable {
    /// The user allowed them.
    case allowed
    /// The user refused them, or turned them off in System Settings.
    case refused
    /// The user hasn't been asked, or hasn't answered.
    case notAsked
}

/// Reads and asks for macOS's permission to show notifications. The app's implementation uses
/// `UserNotifications`; tests use a fake.
@MainActor
public protocol AlertPermissionProviding: AnyObject {
    /// The permission now, without asking for it.
    func permissionStatus() async -> AlertPermissionStatus
    /// Asks the user, and returns what they answered.
    func requestPermission() async -> AlertPermissionStatus
    /// Opens Gauge's page in System Settings → Notifications.
    func openNotificationSettings()
}

/// The permission to show notifications as ``NotifyMeRow`` needs it. Set in the environment of
/// Settings by the app.
///
/// The user is asked only when they turn an alert on, never at launch.
@MainActor
@Observable
public final class AlertPermission {
    /// The permission when last read; nil until then.
    private var status: AlertPermissionStatus?
    /// Whether macOS is asking the user right now.
    private var isAsking = false
    @ObservationIgnored private let provider: any AlertPermissionProviding

    /// Creates the model. It reads nothing until ``refresh()`` or ``ask()``.
    public init(provider: any AlertPermissionProviding) {
        self.provider = provider
    }

    /// Why an alert that is on can't be shown: refused or never answered. Nil when it can,
    /// and while that isn't known or macOS is asking.
    public var problem: AlertPermissionStatus? {
        switch status {
        case .refused: .refused
        case .notAsked: isAsking ? nil : .notAsked
        case .allowed, nil: nil
        }
    }

    /// Reads the permission again, as the user may have changed it in System Settings.
    public func refresh() async {
        status = await provider.permissionStatus()
    }

    /// Asks the user, unless they already answered. Call it when they turn an alert on.
    public func ask() async {
        guard !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        status = await provider.permissionStatus()
        if status == .notAsked { status = await provider.requestPermission() }
    }

    /// Opens Gauge's page in System Settings → Notifications.
    public func openSystemSettings() {
        provider.openNotificationSettings()
    }
}
