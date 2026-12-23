import AppKit
import SwiftUI

/// The "Notify Me" switch under an item's warning in Settings, and below it, while the switch
/// is on but macOS doesn't let Gauge show notifications, a row that says so and helps.
///
/// Turning the switch on asks for the permission the first time.
public struct NotifyMeRow: View {
    private let isOn: Binding<Bool>
    private let hasLimit: Bool
    @Environment(AlertPermission.self) private var permission: AlertPermission?

    /// Creates the rows. `hasLimit` says whether the warning above has a limit to set
    /// (``WarningRule/hasAdjustableThreshold``) or is just on or off.
    public init(isOn: Binding<Bool>, hasLimit: Bool) {
        self.isOn = isOn
        self.hasLimit = hasLimit
    }

    /// The switch, and the permission row while it is needed.
    public var body: some View {
        Toggle(isOn: askingBinding) {
            Text("Notify Me", bundle: .module)
            if hasLimit {
                Text("When it stays past this limit for 30 seconds.", bundle: .module)
            } else {
                Text("When it lasts for 30 seconds.", bundle: .module)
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

    private func permissionRow(_ permission: AlertPermission, isRefused: Bool) -> some View {
        LabeledContent {
            if isRefused {
                Button {
                    permission.openSystemSettings()
                } label: {
                    Text("Open System Settings", bundle: .module)
                }
            } else {
                Button {
                    Task { await permission.ask() }
                } label: {
                    Text("Allow…", bundle: .module)
                }
            }
        } label: {
            Label {
                if isRefused {
                    Text("Notifications are turned off for Gauge.", bundle: .module)
                } else {
                    Text("Gauge isn’t allowed to send notifications yet.", bundle: .module)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            }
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
