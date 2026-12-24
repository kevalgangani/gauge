import GaugeCore
import OSLog
import Observation
import ServiceManagement
import SwiftUI

/// Whether Gauge starts at login, as macOS has it, and what it says when it refuses a change. For the
/// General page and the Welcome window.
@MainActor
@Observable
final class LaunchAtLogin {
    /// Whether Gauge is registered, including while macOS waits for the user's approval.
    private(set) var isOn: Bool
    /// Whether macOS waits for that approval, in System Settings.
    private(set) var needsApproval: Bool
    /// Why the last change failed; nil once something changed.
    private(set) var error: String?

    @ObservationIgnored private let item: any LoginItemControlling

    private static let logger = Log.logger(category: "app")

    init(item: any LoginItemControlling = SystemLoginItem()) {
        self.item = item
        isOn = item.isEnabled
        needsApproval = item.needsApproval
    }

    /// Reads again what macOS has: the user may have changed it in System Settings.
    func refresh() {
        guard isOn != item.isEnabled || needsApproval != item.needsApproval else { return }
        isOn = item.isEnabled
        needsApproval = item.needsApproval
        error = nil
    }

    /// Registers or unregisters Gauge. False when macOS refuses: ``error`` then says why.
    @discardableResult
    func set(_ isOn: Bool) -> Bool {
        do {
            try item.setEnabled(isOn)
            error = nil
            refresh()
            return true
        } catch {
            Self.logger.error("Launch at login change failed: \(error.localizedDescription, privacy: .public)")
            refresh()
            self.error = error.localizedDescription
            return false
        }
    }

    /// Forgets why the last change failed, as the user is making another.
    func dismissError() { error = nil }
}

/// Says why macOS refused to change the login item.
struct LaunchAtLoginError: View {
    let error: String

    var body: some View {
        Label(error, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
