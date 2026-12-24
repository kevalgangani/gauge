import AppKit
import GaugeCore
import SwiftUI

/// The "Notify Me" switch under an item's warning in Settings, and below it, while the switch
/// is on but macOS doesn't let Gauge show notifications, a row that says so and helps.
///
/// Turning the switch on asks for the permission the first time.
public struct NotifyMeRow: View {
    private let isOn: Binding<Bool>
    private let limit: WarningRule.Comparison?
    @Environment(AlertPermission.self) private var permission: AlertPermission?

    /// Creates the rows. `limit` says on which side of the limit set above the warning is, and is
    /// `nil` for a warning that is just on or off (``WarningRule/hasAdjustableThreshold``).
    public init(isOn: Binding<Bool>, limit: WarningRule.Comparison?) {
        self.isOn = isOn
        self.limit = limit
    }

    /// The switch, and the permission row while it is needed.
    public var body: some View {
        Toggle(isOn: askingBinding) {
            Text("Notify Me", bundle: .module)
            switch limit {
            case .above: Text("When it stays above this limit for 30 seconds.", bundle: .module)
            case .below: Text("When it stays below this limit for 30 seconds.", bundle: .module)
            case nil: Text("When it lasts for 30 seconds.", bundle: .module)
            }
        }
        .task(id: isOn.wrappedValue) { await refresh() }
        // The user may have changed it in System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task { await refresh() }
        }
        if isOn.wrappedValue, let permission, let problem = permission.problem {
            permissionRow(permission, isRefused: problem == .refused)
        }
    }

    @ViewBuilder private func permissionRow(_ permission: AlertPermission, isRefused: Bool) -> some View {
        if isRefused {
            PermissionRow(
                Text("Notifications are turned off for Gauge.", bundle: .module),
                button: Text("Open System Settings", bundle: .module), action: permission.openSystemSettings)
        } else {
            PermissionRow(
                Text("Gauge isn't allowed to send notifications yet.", bundle: .module),
                button: Text("Allow", bundle: .module), action: { Task { await permission.ask() } })
        }
    }

    /// Asks for the permission when the user turns the switch on.
    private var askingBinding: Binding<Bool> {
        Binding(
            get: { isOn.wrappedValue },
            set: { newValue in
                isOn.wrappedValue = newValue
                if newValue, let permission { Task { await permission.ask() } }
            })
    }

    private func refresh() async {
        if isOn.wrappedValue { await permission?.refresh() }
    }
}
