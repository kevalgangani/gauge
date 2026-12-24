import GaugeCore
import GaugeUI
import SwiftUI

/// App-wide settings: launch at login, update frequency and pausing, temperature unit, the order of
/// the menu bar, history, every keyboard shortcut and the Welcome window.
struct GeneralSettingsPane: View {
    @Bindable private var model: SettingsModel
    private let loginItem: any LoginItemControlling
    @Environment(WelcomeWindowController.self) private var welcome
    @State private var isConfirmingClearHistory = false
    @State private var isEditingShortcuts = false

    init(model: SettingsModel, loginItem: any LoginItemControlling = SystemLoginItem()) {
        self.model = model
        self.loginItem = loginItem
    }

    var body: some View {
        Form {
            Section {
                LaunchAtLoginRows(loginItem: loginItem)
                frequency
                temperatureUnit
                pause
            }
            MenuBarOrderSection(model: model)
            history
            Section {
                shortcuts
                LabeledContent("Welcome window") {
                    Button("Show") { welcome.show() }
                        .accessibilityLabel("Show Welcome Window")
                        .centeredInFormRow()
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Monitoring

    private var frequency: some View {
        Picker(selection: $model.updateFrequency) {
            ForEach(UpdateFrequency.allCases) { frequency in
                Text(Self.name(of: frequency)).tag(frequency)
            }
        } label: {
            Text("Update frequency")
            Text("Every 5, 3 or 2 seconds, or every second.")
        }
        .pickerStyle(.segmented)
    }

    /// The segment title of `frequency`.
    private static func name(of frequency: UpdateFrequency) -> LocalizedStringResource {
        switch frequency {
        case .verySlow: "Very Slow"
        case .slow: "Slow"
        case .medium: LocalizedStringResource("frequency.medium", defaultValue: "Medium")
        case .fast: "Fast"
        }
    }

    private var temperatureUnit: some View {
        Picker("Temperature unit", selection: $model.temperatureUnit) {
            Text("Celsius").tag(TemperatureUnit.celsius)
            Text("Fahrenheit").tag(TemperatureUnit.fahrenheit)
        }
        .pickerStyle(.segmented)
    }

    private var pause: some View {
        LabeledContent {
            Button(model.isPaused ? "Resume" : "Pause") { model.togglePause() }
                .accessibilityLabel(model.isPaused ? "Resume Monitoring" : "Pause Monitoring")
        } label: {
            Text("Pause monitoring")
            if model.isPaused {
                Text("Paused. Menu bar items show their last values, dimmed, and history isn't recorded.")
            } else {
                Text("Items keep their last values, dimmed.")
            }
        }
        .help("Stops new readings and history until you resume. Gauge always starts monitoring when it opens.")
    }

    // MARK: - History

    private var history: some View {
        Section("History") {
            Toggle(isOn: $model.keepsHistory) {
                Text("Keep history")
                if model.keepsHistory {
                    Text("Stored only on this Mac, for up to 30 days.")
                } else {
                    Text("History is off. Recorded history was deleted.")
                }
            }
            LabeledContent {
                Button("Clear History") { isConfirmingClearHistory = true }
                    .disabled(!model.keepsHistory || !model.isHistoryAvailable)
                    .confirmationDialog("Clear all recorded history?", isPresented: $isConfirmingClearHistory) {
                        Button("Clear History", role: .destructive) { model.clearHistory() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("This can't be undone.")
                    }
            } label: {
                Text("Recorded so far")
                Text("Asks first. This can't be undone.")
            }
        }
    }

    // MARK: - Shortcuts

    private var shortcuts: some View {
        LabeledContent {
            Button("Edit Shortcuts") { isEditingShortcuts = true }
                .sheet(isPresented: $isEditingShortcuts) { ShortcutsSheet(model: model) }
        } label: {
            Text("Keyboard shortcuts")
            Text("Set one for each dropdown, and for Next Sound Output, Mic Mute and Keep Awake.")
        }
    }
}
