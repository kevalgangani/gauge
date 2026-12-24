import ServiceManagement

/// Whether Gauge starts when the user logs in. A protocol so the Welcome window and the General page
/// can be tested without registering anything with macOS.
@MainActor
protocol LoginItemControlling {
    /// Whether Gauge is registered to start at login, including while macOS waits for the
    /// user's approval in System Settings.
    var isEnabled: Bool { get }
    /// Whether macOS waits for that approval.
    var needsApproval: Bool { get }
    /// Registers or unregisters Gauge as a login item.
    func setEnabled(_ isOn: Bool) throws
    /// Opens the place in System Settings where the user approves it.
    func openSystemSettings()
}

/// The app's own login item, through `SMAppService.mainApp`.
struct SystemLoginItem: LoginItemControlling {
    var isEnabled: Bool {
        let status = SMAppService.mainApp.status
        return status == .enabled || status == .requiresApproval
    }

    var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    func setEnabled(_ isOn: Bool) throws {
        if isOn {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
