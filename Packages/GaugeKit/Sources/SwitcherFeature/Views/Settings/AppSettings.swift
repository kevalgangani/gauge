import GaugeCore
import GaugeUI
import SwiftUI

/// The apps with a rule of their own.
struct AppRuleSettings: View {
    let settings: SwitcherSettings

    var body: some View {
        Section {
            ForEach(ChosenApp.sorted(settings.appRules.keys)) { app in
                ChosenAppRow(app: app) {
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
                ChosenAppRow(app: app) {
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

/// Asks for apps and passes on where they are.
private struct AddAppsButton: View {
    let add: ([URL]) -> Void

    var body: some View {
        AddButton(Text("Add Apps", bundle: .module)) { add(AppPicker.choose(allowsSeveral: true)) }
    }
}

extension SwitcherSettings {
    /// Gives each of the apps at `urls` that has no rule the one that leaves it out: whoever goes
    /// to the trouble of naming an app mostly wants to be rid of it.
    func addRules(forAppsAt urls: [URL]) {
        for id in ChosenApp.ids(at: urls) where appRules[id] == nil { appRules[id] = .never }
    }

    /// Takes no new pictures while one of the apps at `urls` is in front.
    func pauseNewPictures(inAppsAt urls: [URL]) {
        previewPausedApps += ChosenApp.ids(at: urls).filter { !previewPausedApps.contains($0) }
    }
}
