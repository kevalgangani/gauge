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
    @ObservationIgnored private let engine: SwitcherEngine

    /// The switcher, with the settings saved in the standard user defaults.
    public convenience init() {
        self.init(engine: SwitcherEngine(settings: SwitcherSettings()))
    }

    init(engine: SwitcherEngine) {
        self.engine = engine
        settings = engine.settings
    }

    /// Whether the switcher is on. Setting it saves it and, once ``apply()`` has been called for
    /// the first time, starts or stops the switcher.
    public var isEnabled: Bool {
        get { settings.isEnabled }
        set { settings.isEnabled = newValue }
    }

    /// Starts or stops the switcher to match its settings. Call once launch has finished: the
    /// first call also turns macOS's own shortcuts back on if an earlier run couldn't.
    public func apply() { engine.apply() }

    /// The switcher's whole Settings page, as one tab.
    public var tabs: [SettingsToolTab] {
        let page = SwitcherSettingsView(
            settings: settings, gate: engine.gate, recorder: engine.recorder, permissions: engine.permissions)
        let tab = SettingsToolTab(
            id: "switcher", title: LocalizedStringResource("App Switcher", bundle: .switcherFeature),
            content: AnyView(page))
        return [tab]
    }
}
