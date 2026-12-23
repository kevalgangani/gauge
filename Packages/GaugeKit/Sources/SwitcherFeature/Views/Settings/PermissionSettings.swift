import SwiftUI

/// What the switcher may do, and why it isn't working if it isn't.
struct PermissionSettings: View {
    let reason: StandingAside?
    let permissions: SwitcherPermissions

    /// How often to look while the page is open, so it is up to date before the user looks.
    private static let interval: Duration = .seconds(1)

    var body: some View {
        Section {
            if let reason { StandingAsideWarning(reason: reason) }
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
                Label {
                    Text("Allowed", bundle: .module).foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "checkmark").foregroundStyle(.green)
                }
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

/// Why the switcher isn't working although it is on.
struct StandingAsideWarning: View {
    let reason: StandingAside

    var body: some View {
        Label {
            Text(PermissionSettings.explanation(of: reason))
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
        }
    }
}
