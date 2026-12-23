import GaugeCore
import GaugeUI
import OSLog
import ServiceManagement
import SwiftUI

/// App-wide settings: launch at login, update frequency and pausing, temperature unit, history,
/// and the modules' dropdown hotkeys.
struct GeneralSettingsPane: View {
    @Bindable var model: SettingsModel
    @Environment(WelcomeWindowController.self) private var welcome

    @State private var loginItemStatus = SMAppService.mainApp.status
    @State private var launchAtLoginError: String?
    @State private var isConfirmingClearHistory = false

    private static let logger = Log.logger(category: "app")

    var body: some View {
        Form {
            Section {
                SettingsPageHeader(appearance: .general)
            }
            Section {
                Toggle("Launch at login", isOn: launchAtLoginBinding)
                launchAtLoginNote
            }
            MenuBarOrderSection(model: model)
            monitoringSection
            Section {
                SettingsPicker("Temperature unit", selection: $model.temperatureUnit) {
                    Text("Celsius (°C)").tag(TemperatureUnit.celsius)
                    Text("Fahrenheit (°F)").tag(TemperatureUnit.fahrenheit)
                }
            }
            historySection
            HotkeysSettingsSection(model: model)
            Section {
                LabeledContent("Show Welcome window again") {
                    Button("Show") { welcome.show() }
                        .centeredInFormRow()
                }
            }
        }
        .formStyle(.grouped)
        // The user may have changed Login Items in System Settings, or in the Welcome window,
        // while this window wasn't the key window.
        .onAppear { loginItemStatus = SMAppService.mainApp.status }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            loginItemStatus = SMAppService.mainApp.status
        }
    }

    private var monitoringSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Picker("Update frequency", selection: $model.updateFrequency) {
                    ForEach(UpdateFrequency.allCases) { frequency in
                        Text(Self.name(of: frequency)).tag(frequency)
                    }
                }
                .pickerStyle(.segmented)
                Text("Every 5 s · 3 s · 2 s · 1 s")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            LabeledContent {
                Button(model.isPaused ? "Resume" : "Pause") { model.togglePause() }
                    .accessibilityLabel(model.isPaused ? "Resume Monitoring" : "Pause Monitoring")
            } label: {
                Text("Pause monitoring")
                Text(
                    model.isPaused
                        ? "Paused. Menu bar items show their last values, dimmed, and history isn't recorded."
                        : "Stops updates and history until you resume. Gauge always starts monitoring when it opens."
                )
            }
        }
    }

    /// The segment title of `frequency`.
    private static func name(of frequency: UpdateFrequency) -> LocalizedStringKey {
        switch frequency {
        case .verySlow: "Very Slow"
        case .slow: "Slow"
        case .medium: "Medium"
        case .fast: "Fast"
        }
    }

    private var historySection: some View {
        Section {
            Toggle("Keep history", isOn: $model.keepsHistory)
            historyNote
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Clear History") { isConfirmingClearHistory = true }
                .disabled(!model.keepsHistory || !model.isHistoryAvailable)
                .confirmationDialog("Clear all recorded history?", isPresented: $isConfirmingClearHistory) {
                    Button("Clear History", role: .destructive) { model.clearHistory() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This can't be undone.")
                }
        }
    }

    @ViewBuilder private var historyNote: some View {
        if model.keepsHistory {
            Text("Stored only on this Mac, for up to 30 days.")
        } else {
            Text("History is off. Recorded history was deleted.")
        }
    }

    @ViewBuilder private var launchAtLoginNote: some View {
        if let launchAtLoginError {
            Label(launchAtLoginError, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.secondary)
                .font(.callout)
        } else if loginItemStatus == .requiresApproval {
            LabeledContent {
                Button("Open Login Items") {
                    SMAppService.openSystemSettingsLoginItems()
                }
            } label: {
                Text("Approve Gauge in System Settings → General → Login Items.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        }
    }

    /// On once registered, including while macOS waits for the user's approval.
    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { loginItemStatus == .enabled || loginItemStatus == .requiresApproval },
            set: setLaunchAtLogin)
    }

    private func setLaunchAtLogin(_ isOn: Bool) {
        do {
            if isOn {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
        } catch {
            Self.logger.error(
                "Launch at login change failed: \(error.localizedDescription, privacy: .public)")
            launchAtLoginError = error.localizedDescription
        }
        loginItemStatus = SMAppService.mainApp.status
    }
}
