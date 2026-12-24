import SwiftUI

/// The switch that starts Gauge at login, and a second row when macOS refuses or waits for the
/// user's approval.
struct LaunchAtLoginRows: View {
    @State private var login: LaunchAtLogin
    private let loginItem: any LoginItemControlling

    init(loginItem: any LoginItemControlling) {
        self.loginItem = loginItem
        _login = State(initialValue: LaunchAtLogin(item: loginItem))
    }

    var body: some View {
        Toggle("Launch at login", isOn: Binding(get: { login.isOn }, set: { login.set($0) }))
            // The user may have changed Login Items in System Settings, or in the Welcome window,
            // while this window wasn't the key window.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                login.refresh()
            }
            .onAppear { login.refresh() }
        if let error = login.error {
            LaunchAtLoginError(error: error)
        } else if login.needsApproval {
            LabeledContent {
                Button("Open Login Items", action: loginItem.openSystemSettings)
            } label: {
                Text("Approve Gauge in System Settings → General → Login Items.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        }
    }
}
