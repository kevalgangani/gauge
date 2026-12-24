import AppKit
import GaugeUI
import SwiftUI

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
            AddAppsButton { settings.addRules(forAppsAt: $0) }
        } header: {
            Text("Rules for single apps", bundle: .module)
        } footer: {
            Text("A rule comes before the choices in Windows.", bundle: .module).foregroundStyle(.secondary)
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
            AddAppsButton { settings.pauseNewPictures(inAppsAt: $0) }
        } header: {
            Text("No new pictures in these apps", bundle: .module)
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

    /// The apps with `ids`, by name. One that is gone has its identifier for a name.
    @MainActor
    static func sorted(
        _ ids: some Sequence<String>, from applications: any ApplicationResolving = WorkspaceApplications()
    ) -> [ChosenApp] {
        ids.map { id in
            let app = applications.application(bundleID: id)
            return ChosenApp(
                id: id, name: app?.name ?? id, icon: app?.icon ?? NSWorkspace.shared.icon(for: .applicationBundle))
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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
                RemoveButton(Text(verbatim: app.name), action: remove)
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

/// Asks for apps and passes on where they are.
private struct AddAppsButton: View {
    let add: ([URL]) -> Void

    var body: some View {
        Button {
            add(AppPicker.choose(allowsSeveral: true))
        } label: {
            Label {
                Text("Add Apps", bundle: .module)
            } icon: {
                Image(systemName: "plus")
            }
        }
        // Not the link style: VoiceOver would call it a link.
        .buttonStyle(.borderless)
        .foregroundStyle(Color.accentColor)
    }
}

extension SwitcherSettings {
    /// Gives each of the apps at `urls` that has no rule the one that leaves it out: whoever goes
    /// to the trouble of naming an app mostly wants to be rid of it.
    func addRules(forAppsAt urls: [URL]) {
        for id in Self.bundleIdentifiers(at: urls) where appRules[id] == nil { appRules[id] = .never }
    }

    /// Takes no new pictures while one of the apps at `urls` is in front.
    func pauseNewPictures(inAppsAt urls: [URL]) {
        previewPausedApps += Self.bundleIdentifiers(at: urls).filter { !previewPausedApps.contains($0) }
    }

    private static func bundleIdentifiers(at urls: [URL]) -> [String] {
        urls.compactMap(WorkspaceApplications().bundleID(ofAppAt:))
            .reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}
