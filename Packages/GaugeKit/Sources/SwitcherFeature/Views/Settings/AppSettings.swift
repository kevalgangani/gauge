import AppKit
import GaugeUI
import SwiftUI
import UniformTypeIdentifiers

/// The apps with a rule of their own.
struct AppRuleSettings: View {
    let settings: SwitcherSettings

    var body: some View {
        Section {
            ForEach(ChosenApp.sorted(settings.appRules.keys)) { app in
                AppRow(app: app) {
                    settings.appRules[app.id] = nil
                } choice: {
                    Picker(selection: rule(for: app)) {
                        Text("Always listed", bundle: .module).tag(AppRule.showWithoutWindows)
                        Text("Only with a window", bundle: .module).tag(AppRule.windowsOnly)
                        Text("Never listed", bundle: .module).tag(AppRule.never)
                    } label: {
                        Text(verbatim: app.name)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            AddAppsButton { ids in
                // Whoever goes to the trouble of naming an app mostly wants to be rid of it.
                for id in ids where settings.appRules[id] == nil { settings.appRules[id] = .never }
            }
        } header: {
            Text("Rules for Single Apps", bundle: .module)
        } footer: {
            Text("A rule comes before the choices above.", bundle: .module).foregroundStyle(.secondary)
        }
    }

    private func rule(for app: ChosenApp) -> Binding<AppRule> {
        Binding(get: { settings.appRules[app.id] ?? .never }, set: { settings.appRules[app.id] = $0 })
    }
}

/// The apps in front of which no pictures are taken.
struct PausedAppSettings: View {
    let settings: SwitcherSettings

    var body: some View {
        Section {
            ForEach(ChosenApp.sorted(settings.previewPausedApps)) { app in
                AppRow(app: app) {
                    settings.previewPausedApps.removeAll { $0 == app.id }
                } choice: {
                    EmptyView()
                }
            }
            AddAppsButton { ids in
                settings.previewPausedApps += ids.filter { !settings.previewPausedApps.contains($0) }
            }
        } header: {
            Text("No New Pictures in These Apps", bundle: .module)
        } footer: {
            Text(
                "For apps that need all of the Mac's power. While one is in front, no window is pictured.",
                bundle: .module
            )
            .foregroundStyle(.secondary)
        }
    }
}

/// An app the user has named, whether or not it is still installed.
struct ChosenApp: Identifiable {
    /// Its bundle identifier.
    let id: String
    let name: String
    let icon: NSImage

    @MainActor
    init(id: String) {
        self.id = id
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? id
        icon = url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .applicationBundle)
    }

    @MainActor
    static func sorted(_ ids: some Sequence<String>) -> [ChosenApp] {
        ids.map(ChosenApp.init).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// A chosen app with what is chosen for it and a button to take it off the list.
private struct AppRow<Choice: View>: View {
    let app: ChosenApp
    let remove: () -> Void
    @ViewBuilder let choice: Choice

    var body: some View {
        LabeledContent {
            HStack {
                choice
                Button(action: remove) {
                    Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Remove \(app.name)", bundle: .module))
                .help(Text("Remove \(app.name)", bundle: .module))
            }
        } label: {
            Label {
                Text(verbatim: app.name)
            } icon: {
                Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
            }
        }
    }
}

/// Opens a panel to choose apps in, and passes on their bundle identifiers.
private struct AddAppsButton: View {
    let add: ([String]) -> Void

    var body: some View {
        Button {
            let panel = NSOpenPanel()
            panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
            panel.allowedContentTypes = [.applicationBundle]
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = true
            panel.prompt = String(localized: "Add", bundle: .module)
            guard panel.runModal() == .OK else { return }
            let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
            add(ids.reduce(into: []) { if !$0.contains($1) { $0.append($1) } })
        } label: {
            Text("Add Apps", bundle: .module)
        }
    }
}
