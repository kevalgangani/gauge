import GaugeUI
import Observation
import SwiftUI

/// Gauge's replacement for ⌘Tab: lists apps and windows and brings the chosen one forward.
///
/// It is off until the user turns it on in Settings, and does nothing until ``apply()``.
@MainActor
@Observable
public final class AppSwitcher: SettingsTool {
    let settings: SwitcherSettings

    /// The switcher, with the settings saved in the standard user defaults.
    public convenience init() {
        self.init(settings: SwitcherSettings())
    }

    init(settings: SwitcherSettings) {
        self.settings = settings
    }

    /// Whether the switcher is on. Setting it saves it and starts or stops the switcher.
    public var isEnabled: Bool {
        get { settings.isEnabled }
        set { settings.isEnabled = newValue }
    }

    /// Starts or stops the switcher to match its settings. Call once launch has finished.
    public func apply() {}

    /// The rows of the switcher's Settings page.
    public var settingsView: AnyView { AnyView(EmptyView()) }
}
