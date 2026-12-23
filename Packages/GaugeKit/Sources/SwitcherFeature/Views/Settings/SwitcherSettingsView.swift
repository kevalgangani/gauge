import GaugeUI
import SwiftUI

/// The switcher's Settings page, as sections for the app's form.
struct SwitcherSettingsView: View {
    let settings: SwitcherSettings
    let gate: SwitcherGate
    let recorder: ShortcutRecorder
    let permissions: SwitcherPermissions

    var body: some View {
        Group {
            PermissionSettings(reason: gate.reason, permissions: permissions)
            ShortcutSettings(settings: settings, recorder: recorder)
            LookSettings(settings: settings)
            ListSettings(settings: settings)
            AppRuleSettings(settings: settings)
            if settings.layout.showsPictures { PausedAppSettings(settings: settings) }
        }
        .disabled(!settings.isEnabled)
    }
}

/// What the switcher may do, and why it isn't working if it isn't.
struct PermissionSettings: View {
    let reason: StandingAside?
    let permissions: SwitcherPermissions

    /// How often to look while the page is open, so it is up to date before the user looks.
    private static let interval: Duration = .seconds(1)

    var body: some View {
        Section {
            if let reason {
                Label {
                    Text(Self.explanation(of: reason))
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                }
            }
            row(
                Text("Accessibility", bundle: .module),
                Text("Needed to see the shortcuts and to list and bring forward windows.", bundle: .module),
                // Also when macOS says it is allowed and doesn't act like it: it is put right there.
                isAllowed: permissions.hasAccessibility && reason != .keysRefused,
                ask: permissions.askForAccessibility)
            row(
                Text("Screen Recording", bundle: .module),
                Text("Only for pictures of windows. Without it, app icons take their place.", bundle: .module),
                isAllowed: permissions.hasScreenRecording, ask: permissions.askForScreenRecording)
        } header: {
            Text("Permissions", bundle: .module)
        }
        .task {
            while !Task.isCancelled {
                await permissions.refresh()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    private func row(_ title: Text, _ detail: Text, isAllowed: Bool, ask: @escaping () -> Void) -> some View {
        LabeledContent {
            if isAllowed {
                Text("Allowed", bundle: .module).foregroundStyle(.secondary)
            } else {
                Button(action: ask) { Text("Open System Settings", bundle: .module) }
            }
        } label: {
            title
            detail
        }
    }

    static func explanation(of reason: StandingAside) -> LocalizedStringResource {
        switch reason {
        case .needsAccessibility:
            LocalizedStringResource(
                "The switcher can't work without Accessibility. Until it is allowed, macOS's own switcher answers.",
                bundle: .switcherFeature)
        case .keysRefused:
            LocalizedStringResource(
                "macOS isn't passing keys on, so its own switcher answers. Try turning Accessibility off and on again.",
                bundle: .switcherFeature)
        case .secureInput:
            LocalizedStringResource(
                "A password field or an app keeps typing private. Until it stops, macOS's own switcher answers.",
                bundle: .switcherFeature)
        case .game:
            LocalizedStringResource(
                "A game has taken over a display. Until you leave it, macOS's own switcher answers.",
                bundle: .switcherFeature)
        }
    }
}

/// The three shortcuts, and whether macOS's own give way to them.
private struct ShortcutSettings: View {
    @Bindable var settings: SwitcherSettings
    let recorder: ShortcutRecorder

    var body: some View {
        Section {
            row(.apps, Text("All apps and windows, as chosen below.", bundle: .module))
            row(.windows, Text("Only the windows of the app in front.", bundle: .module))
            Toggle(isOn: $settings.isAllWindowsEnabled) {
                Text("A third shortcut for all windows", bundle: .module)
                Text("Every app's windows, without apps that have none.", bundle: .module)
            }
            if settings.isAllWindowsEnabled { row(.allWindows, nil) }
            Toggle(isOn: $settings.replacesSystemSwitcher) {
                Text("Replace macOS's shortcuts on the same keys", bundle: .module)
                Text("They work again as soon as the switcher is off or Gauge quits.", bundle: .module)
            }
        } header: {
            Text("Shortcuts", bundle: .module)
        } footer: {
            Text(
                "Hold the modifier keys to keep the switcher open and let go to choose. Add Shift to go backwards.",
                bundle: .module
            )
            .foregroundStyle(.secondary)
        }
        .onDisappear { recorder.end() }
        // Its row goes, and with it the only sign that keys are being waited for.
        .onChange(of: settings.isAllWindowsEnabled) { recorder.end() }
    }

    private func row(_ slot: ShortcutSlot, _ detail: Text?) -> some View {
        let isRecording = recorder.slot == slot
        return LabeledContent {
            Button {
                if isRecording { recorder.end() } else { recorder.begin(slot, in: NSApp.keyWindow) }
            } label: {
                if isRecording {
                    Text("Press New Keys", bundle: .module)
                } else {
                    Text(verbatim: settings.shortcut(slot).displayText)
                }
            }
            .disabled(!recorder.isAvailable)
        } label: {
            Text(slot.title)
            if isRecording {
                Text("They need ⌘, ⌥ or ⌃. Esc keeps the ones there are.", bundle: .module)
            } else if let detail {
                detail
            }
            if let conflict = recorder.conflict, conflict.slot == slot {
                Text("Those keys belong to “\(String(localized: conflict.owner.title))”.", bundle: .module)
                    .foregroundStyle(.orange)
            } else if slot == .allWindows, let owner = settings.allWindowsClash {
                Text(
                    "“\(String(localized: owner.title))” has the same keys. Give this one others to make it work.",
                    bundle: .module
                )
                .foregroundStyle(.orange)
            }
        }
    }
}

extension ShortcutSlot {
    /// What Settings calls it.
    var title: LocalizedStringResource {
        switch self {
        case .apps: LocalizedStringResource("Apps and windows", bundle: .switcherFeature)
        case .windows: LocalizedStringResource("Windows of one app", bundle: .switcherFeature)
        case .allWindows: LocalizedStringResource("All windows", bundle: .switcherFeature)
        }
    }
}
