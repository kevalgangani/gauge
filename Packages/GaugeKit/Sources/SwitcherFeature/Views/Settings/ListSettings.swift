import SwiftUI

/// Which windows and apps are listed.
struct ListSettings: View {
    @Bindable var settings: SwitcherSettings

    var body: some View {
        Section {
            minimized
            // By last use is where they are anyway.
            if settings.minimizedPlacement != .normal {
                Toggle(isOn: $settings.hiddenAppsLikeMinimized) {
                    Text("Treat hidden apps' windows the same", bundle: .module)
                }
            }
            Toggle(isOn: $settings.showsFullscreen) {
                Text("List fullscreen windows", bundle: .module)
            }
            Toggle(isOn: $settings.currentDesktopOnly) {
                Text("Leave out windows on other Spaces", bundle: .module)
                Text("Fullscreen windows stay listed.", bundle: .module)
            }
            Toggle(isOn: $settings.currentDisplayOnly) {
                Text("Leave out windows on other displays", bundle: .module)
                Text("Apps without a window are left out too.", bundle: .module)
            }
        } header: {
            Text("Windows", bundle: .module)
        }
        Section {
            Toggle(isOn: $settings.oneEntryPerApp) {
                Text("List each app once", bundle: .module)
                Text(
                    "“\(String(localized: ShortcutSlot.apps.title))” then shows only an app's latest window.",
                    bundle: .module)
            }
            windowlessApps
        } header: {
            Text("Apps", bundle: .module)
        }
    }

    private var minimized: some View {
        Picker(selection: $settings.minimizedPlacement) {
            Text("By Last Use", bundle: .module).tag(MinimizedPlacement.normal)
            Text("At the End", bundle: .module).tag(MinimizedPlacement.end)
            Text("Not at All", bundle: .module).tag(MinimizedPlacement.hidden)
        } label: {
            Text("Minimized windows", bundle: .module)
        }
        .pickerStyle(.segmented)
    }

    private var windowlessApps: some View {
        let isOverridden = settings.keepsEveryAppReachable
        return Picker(selection: isOverridden ? .constant(.all) : $settings.windowlessApps) {
            Text(
                String(localized: "windowlessApps.none", defaultValue: "None", bundle: .module)
            ).tag(WindowlessApps.none)
            Text("Finder", bundle: .module).tag(WindowlessApps.finder)
            Text("All", bundle: .module).tag(WindowlessApps.all)
        } label: {
            Text("Apps without a window", bundle: .module)
            if isOverridden {
                Text(
                    """
                    While ⌘⇥ opens Gauge's switcher, apps without a window are always listed. \
                    Your own choice is kept.
                    """,
                    bundle: .module)
            }
        }
        .pickerStyle(.segmented)
        .disabled(isOverridden)
    }
}
