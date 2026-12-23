import SwiftUI

/// The three shortcuts, and whether macOS's own give way to them.
///
/// Not the shared shortcut row: its recorder field never gets ⌘⇥, which macOS takes first.
struct ShortcutSettings: View {
    @Bindable var settings: SwitcherSettings
    let recorder: ShortcutRecorder

    var body: some View {
        Section {
            row(.apps)
            row(.windows)
            row(.allWindows, Text("Every app's windows, without apps that have none.", bundle: .module))
            Toggle(isOn: $settings.replacesSystemSwitcher) {
                Text("Replace macOS's shortcuts on the same keys", bundle: .module)
                Text("They work again as soon as the switcher is off or Gauge quits.", bundle: .module)
            }
        } header: {
            Text("Shortcuts", bundle: .module)
        } footer: {
            Text(
                "Hold the modifier keys to keep it open and let go to choose. Add Shift to go backwards.",
                bundle: .module
            )
            .foregroundStyle(.secondary)
        }
        .onDisappear { recorder.end() }
        // Its button goes, and with it the only sign that keys are being waited for.
        .onChange(of: settings.isAllWindowsEnabled) { recorder.end() }
    }

    /// The third shortcut has a switch, and keys only while it is on.
    private func row(_ slot: ShortcutSlot, _ detail: Text? = nil) -> some View {
        LabeledContent {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if slot != .allWindows || settings.isAllWindowsEnabled { keys(of: slot) }
                if slot == .allWindows {
                    // Not labelsHidden(): with it, VoiceOver's press doesn't reach the switch.
                    Toggle(isOn: $settings.isAllWindowsEnabled) { Text(verbatim: "") }
                        .toggleStyle(.switch)
                        .accessibilityLabel(Text(slot.title))
                }
            }
        } label: {
            label(of: slot, detail)
        }
    }

    private func keys(of slot: ShortcutSlot) -> some View {
        let isRecording = recorder.slot == slot
        return Button {
            if isRecording { recorder.end() } else { recorder.begin(slot, in: NSApp.keyWindow) }
        } label: {
            if isRecording {
                Text("Press New Keys", bundle: .module)
            } else {
                Text(verbatim: settings.shortcut(slot).displayText)
            }
        }
        .disabled(!recorder.isAvailable)
    }

    @ViewBuilder private func label(of slot: ShortcutSlot, _ detail: Text?) -> some View {
        Text(slot.title)
        if recorder.slot == slot {
            Text("They need ⌘, ⌥ or ⌃. Esc keeps the ones there are.", bundle: .module)
        } else if let detail {
            detail
        }
        if let conflict = recorder.conflict, conflict.slot == slot {
            Text("Those keys belong to “\(String(localized: conflict.owner.title))”.", bundle: .module)
                .foregroundStyle(.orange)
        } else if slot == .allWindows, settings.isAllWindowsEnabled, let owner = settings.allWindowsClash {
            Text(
                "“\(String(localized: owner.title))” has the same keys. Give this one others to make it work.",
                bundle: .module
            )
            .foregroundStyle(.orange)
        }
    }
}

extension ShortcutSlot {
    /// What Settings calls it.
    var title: LocalizedStringResource {
        switch self {
        case .apps: LocalizedStringResource("All apps and windows", bundle: .switcherFeature)
        case .windows: LocalizedStringResource("Windows of the app in front", bundle: .switcherFeature)
        case .allWindows: LocalizedStringResource("All windows", bundle: .switcherFeature)
        }
    }
}
