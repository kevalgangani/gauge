import GaugeUI
import SwiftUI

/// The tabs of the switcher's Settings page, in order. The raw values are their ids.
enum SwitcherSettingsTab: String, CaseIterable, Sendable {
    case shortcuts, appearance, windows, apps

    var title: LocalizedStringResource {
        switch self {
        case .shortcuts: LocalizedStringResource("Shortcuts", bundle: .switcherFeature)
        case .appearance: LocalizedStringResource("Appearance", bundle: .switcherFeature)
        case .windows: LocalizedStringResource("Windows", bundle: .switcherFeature)
        case .apps: LocalizedStringResource("Apps", bundle: .switcherFeature)
        }
    }
}

/// One tab of the switcher's Settings page, as sections for the app's form.
struct SwitcherSettingsView: View {
    let tab: SwitcherSettingsTab
    let settings: SwitcherSettings
    let gate: SwitcherGate
    let recorder: ShortcutRecorder
    let permissions: SwitcherPermissions

    var body: some View {
        Group {
            switch tab {
            case .shortcuts:
                // Also with the permissions, further down: here it is seen as the page opens.
                if let reason = gate.reason {
                    Section { WarningLabel(Text(PermissionSettings.explanation(of: reason))) }
                }
                ShortcutSettings(settings: settings, recorder: recorder)
                PermissionSettings(reason: gate.reason, permissions: permissions)
            case .appearance:
                LookSettings(settings: settings)
            case .windows:
                ListSettings(settings: settings)
            case .apps:
                AppRuleSettings(settings: settings)
                if settings.layout.showsPictures { PausedAppSettings(settings: settings) }
            }
        }
        .disabled(!settings.isEnabled)
    }
}
