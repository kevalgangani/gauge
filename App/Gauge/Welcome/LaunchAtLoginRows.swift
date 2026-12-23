import GaugeCore
import OSLog
import ServiceManagement
import SwiftUI

/// The switch that starts Gauge at login, and a second row when macOS refuses or waits for the
/// user's approval.
struct LaunchAtLoginRows: View {
    let loginItem: any LoginItemControlling
    /// What macOS has, read again whenever it may have changed.
    @State private var status: Status
    @State private var error: String?

    private struct Status: Equatable {
        let isOn: Bool
        let needsApproval: Bool

        @MainActor init(_ item: any LoginItemControlling) {
            isOn = item.isEnabled
            needsApproval = item.needsApproval
        }
    }

    private static let logger = Log.logger(category: "app")

    init(loginItem: any LoginItemControlling) {
        self.loginItem = loginItem
        _status = State(initialValue: Status(loginItem))
    }

    var body: some View {
        // On once registered, including while macOS waits for the user's approval.
        Toggle("Launch at login", isOn: Binding(get: { status.isOn }, set: set))
            // The user may have changed Login Items in System Settings, or in the Welcome window,
            // while this window wasn't the key window.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                status = Status(loginItem)
            }
            .onAppear { status = Status(loginItem) }
        if let error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.secondary)
                .font(.callout)
        } else if status.needsApproval {
            LabeledContent {
                Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
            } label: {
                Text("Approve Gauge in System Settings → General → Login Items.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        }
    }

    private func set(_ isOn: Bool) {
        do {
            try loginItem.setEnabled(isOn)
            error = nil
        } catch {
            Self.logger.error("Launch at login change failed: \(error.localizedDescription, privacy: .public)")
            self.error = error.localizedDescription
        }
        status = Status(loginItem)
    }
}
