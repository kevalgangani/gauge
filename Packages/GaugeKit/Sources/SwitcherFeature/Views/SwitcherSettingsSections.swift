import AppKit
import GaugeUI
import SwiftUI

/// Accessibility and Screen Recording, with a way to allow each.
struct SwitcherPermissionsSection: View {
    let switcher: AppSwitcher
    let needsScreenRecording: Bool

    @State private var hasScreenRecording = PreviewStore.hasPermission
    @State private var hasAccessibility = AXIsProcessTrusted()

    var body: some View {
        Section {
            permission(
                Text("Accessibility", bundle: .module),
                Text("Needed to watch the shortcut and to read and switch windows.", bundle: .module),
                granted: hasAccessibility && !switcher.needsAccessibility
            ) {
                switcher.retryAccessibility()
                NSWorkspace.shared.open(Self.privacyURL("Privacy_Accessibility"))
            }
            if needsScreenRecording {
                permission(
                    Text("Screen Recording", bundle: .module),
                    Text("Needed for window previews. Without it, cards show app icons.", bundle: .module),
                    granted: hasScreenRecording
                ) {
                    CGRequestScreenCaptureAccess()
                    NSWorkspace.shared.open(Self.privacyURL("Privacy_ScreenCapture"))
                }
            }
            if let reason = switcher.pausedReason {
                LabeledContent {
                    EmptyView()
                } label: {
                    Text("Paused", bundle: .module)
                    switch reason {
                    case .secureInput:
                        Text(
                            "A password field is taking the keyboard, so ⌘Tab is macOS’s until you leave it.",
                            bundle: .module)
                    case .game:
                        Text("A game owns the display, so ⌘Tab is macOS’s while it’s in front.", bundle: .module)
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            hasScreenRecording = PreviewStore.hasPermission
            hasAccessibility = AXIsProcessTrusted()
        }
    }

    private func permission(_ name: Text, _ caption: Text, granted: Bool, allow: @escaping () -> Void) -> some View {
        LabeledContent {
            if granted {
                Text("Allowed", bundle: .module).foregroundStyle(.green)
            } else {
                Button(action: allow) { Text("Open System Settings", bundle: .module) }
            }
        } label: {
            name
            caption
        }
    }

    static func privacyURL(_ pane: String) -> URL {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")
            ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")
    }
}

/// The Apps, Windows and All windows shortcuts, and replacing macOS's own.
struct SwitcherShortcutsSection: View {
    let switcher: AppSwitcher
    @Bindable var preferences: SwitcherPreferences

    var body: some View {
        Section {
            row(
                .apps, Text("Apps", bundle: .module),
                Text("Hold to show the switcher, release to switch.", bundle: .module))
            row(
                .windows, Text("Windows", bundle: .module),
                Text(
                    """
                    Windows of the app in front. While the switcher is open, moves between the selected \
                    app’s windows.
                    """, bundle: .module))
            Toggle(isOn: $preferences.usesAllWindowsShortcut) {
                Text("All windows shortcut", bundle: .module)
                Text("A separate shortcut for every app’s windows.", bundle: .module)
            }
            if preferences.usesAllWindowsShortcut {
                row(.allWindows, Text("All windows", bundle: .module), nil)
            }
            Toggle(isOn: $preferences.replacesSystemSwitcher) {
                Text("Replace macOS ⌘Tab and ⌘`", bundle: .module)
                Text(
                    """
                    macOS’s own switcher is off only while Gauge’s is on, and comes back if Gauge quits. \
                    In password fields macOS keeps ⌘Tab.
                    """, bundle: .module)
            }
            Text(
                """
                Hold to navigate, release to switch. Tab, ⇧Tab, arrows or scrolling move; type to filter; \
                W closes a window, Q quits its app, Esc cancels.
                """, bundle: .module
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        } header: {
            Text("Shortcuts", bundle: .module)
        }
        .onDisappear { switcher.stopRecording() }
    }

    private func row(_ field: AppSwitcher.ShortcutField, _ name: Text, _ caption: Text?) -> some View {
        let recording = switcher.recordingField == field
        return LabeledContent {
            Button {
                if recording { switcher.stopRecording() } else { switcher.startRecording(field) }
            } label: {
                if recording {
                    Text("Press a shortcut…", bundle: .module)
                } else {
                    Text(verbatim: shortcut(field).displayText).monospaced()
                }
            }
            .help(Text("Click, then press the new shortcut. Esc cancels.", bundle: .module))
        } label: {
            name
            if let caption { caption }
        }
    }

    private func shortcut(_ field: AppSwitcher.ShortcutField) -> SwitcherShortcut {
        switch field {
        case .apps: preferences.appsShortcut
        case .windows: preferences.windowsShortcut
        case .allWindows: preferences.allWindowsShortcut
        }
    }
}

/// Which windows and apps the switcher lists, and where it shows.
struct SwitcherListedSection: View {
    @Bindable var preferences: SwitcherPreferences

    var body: some View {
        Section {
            SettingsPicker(selection: $preferences.minimizedPlacement) {
                Text("In normal order", bundle: .module).tag(SwitcherPreferences.MinimizedPlacement.normal)
                Text("At the end", bundle: .module).tag(SwitcherPreferences.MinimizedPlacement.end)
                Text("Hide", bundle: .module).tag(SwitcherPreferences.MinimizedPlacement.hidden)
            } label: {
                Text("Minimized windows", bundle: .module)
            }
            if preferences.minimizedPlacement != .normal {
                Toggle(isOn: $preferences.hiddenAppsLikeMinimized) {
                    Text("Treat hidden apps like minimized windows", bundle: .module)
                }
            }
            windowlessPicker
            SettingsPicker(selection: $preferences.placement) {
                Text("Display with the pointer", bundle: .module).tag(SwitcherPreferences.Placement.pointer)
                Text("Display with the menu bar", bundle: .module).tag(SwitcherPreferences.Placement.menuBar)
                Text("Display with the active window", bundle: .module).tag(SwitcherPreferences.Placement.activeWindow)
            } label: {
                Text("Show on", bundle: .module)
            }
            Toggle(isOn: $preferences.showsFullscreen) {
                Text("Show fullscreen windows", bundle: .module)
            }
            Toggle(isOn: $preferences.currentDisplayOnly) {
                Text("Only windows on this display", bundle: .module)
                Text("The display the switcher shows on.", bundle: .module)
            }
            Toggle(isOn: $preferences.currentDesktopOnly) {
                Text("Only windows on this desktop", bundle: .module)
                Text("Fullscreen windows still show.", bundle: .module)
            }
        } header: {
            Text("What’s listed", bundle: .module)
        }
    }

    @ViewBuilder private var windowlessPicker: some View {
        let locked = preferences.effectiveWindowlessApps != preferences.windowlessApps
        SettingsPicker(selection: $preferences.windowlessApps) {
            Text("Don’t show", bundle: .module).tag(SwitcherPreferences.WindowlessApps.none)
            Text("Finder only", bundle: .module).tag(SwitcherPreferences.WindowlessApps.finder)
            Text("All apps", bundle: .module).tag(SwitcherPreferences.WindowlessApps.all)
        } label: {
            Text("Apps with no open window", bundle: .module)
            if locked {
                Text("All apps while ⌘Tab is replaced, so every running app stays reachable.", bundle: .module)
            }
        }
        .disabled(locked)
    }
}
