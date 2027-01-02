import GaugeUI
import SwiftUI

/// The rows of Clipboard's Privacy tab, as sections for the app's form.
struct PrivacyTab: View {
    @Bindable var settings: ClipboardSettings
    let pages: PageDesktop

    var body: some View {
        Section {
            Toggle(isOn: $settings.skipsPrivate) {
                Text("Skip passwords and private items", bundle: .module)
                Text("Leaves out what an app marks as confidential or temporary.", bundle: .module)
            }
            Toggle(isOn: $settings.savesOtherDevices) {
                Text("Save what is copied on other devices", bundle: .module)
                Text("Your other Apple devices can share their clipboard with this Mac.", bundle: .module)
            }
            SettingsPicker(selection: $settings.secrets) {
                Text("Hide in history", bundle: .module).tag(SecretHandling.hide)
                Text("Don't save", bundle: .module).tag(SecretHandling.skip)
                Text("Save as usual", bundle: .module).tag(SecretHandling.save)
            } label: {
                Text("Text that looks like a password, key or card number", bundle: .module)
                Text("Gauge can't recognize every one.", bundle: .module)
            }
            Toggle(isOn: $settings.hidesFromCapture) {
                Text("Hide history from screen sharing and screenshots", bundle: .module)
                Text("Some apps that record the screen may still show the history.", bundle: .module)
            }
        }
        .disabled(!settings.isEnabled)
        SkippedAppsSection(settings: settings, pages: pages)
        SkippedWordsSection(settings: settings)
    }
}

/// The apps from which nothing is saved.
private struct SkippedAppsSection: View {
    let settings: ClipboardSettings
    let pages: PageDesktop

    /// What the apps on the list from the start are called, for a Mac without them.
    private static let names = [
        // not a text: names of apps
        "com.apple.Passwords": "Passwords", "com.apple.keychainaccess": "Keychain Access",
        "com.1password.1password": "1Password",
    ]

    var body: some View {
        Section {
            ForEach(ChosenApp.sorted(settings.skippedApps, names: Self.names, from: pages.applications)) { app in
                ChosenAppRow(app: app) { settings.skippedApps.removeAll { $0 == app.id } }
            }
            AddButton(Text("Add Apps", bundle: .module)) { settings.skipApps(at: pages.chooseApps(), pages) }
        } header: {
            Text("Never save what is copied from these apps", bundle: .module)
        }
        .disabled(!settings.isEnabled)
    }
}

/// The words that keep a text from being saved.
private struct SkippedWordsSection: View {
    let settings: ClipboardSettings
    @State private var word = ""

    var body: some View {
        Section {
            ForEach(settings.skippedWords, id: \.self) { word in
                LabeledContent {
                    RemoveButton(Text(verbatim: word)) { settings.skippedWords.removeAll { $0 == word } }
                } label: {
                    Text(verbatim: word).lineLimit(2)
                }
            }
            HStack {
                TextField(text: $word, prompt: Text("Word or phrase", bundle: .module)) {
                    Text("Word or phrase", bundle: .module)
                }
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .onSubmit(add)
                Button(action: add) { Text("Add", bundle: .module) }
                    .accessibilityLabel(Text("Add Word", bundle: .module))
                    .disabled(!ClipboardSettings.canSkip(word))
            }
        } header: {
            Text("Never save text with these words", bundle: .module)
        } footer: {
            Text("In upper or lower case, and also as a part of longer words.", bundle: .module)
                .foregroundStyle(.secondary)
        }
        .disabled(!settings.isEnabled)
    }

    private func add() {
        guard ClipboardSettings.canSkip(word) else { return }
        settings.skipWord(word)
        word = ""
    }
}

extension ClipboardSettings {
    /// Saves nothing from the apps at `urls` any more. Those on the list already stay there once.
    func skipApps(at urls: [URL], _ pages: PageDesktop) {
        let known = Set(skippedApps.map { $0.lowercased() })
        let new = ChosenApp.ids(at: urls, from: pages.applications).filter { !known.contains($0.lowercased()) }
        if !new.isEmpty { skippedApps += new }
    }

    /// Whether `word` has anything that can be looked for in a text.
    static func canSkip(_ word: String) -> Bool { !ListedWords([word]).isEmpty }

    /// Saves nothing with `word` in it any more, unless it is on the list already, in any case.
    func skipWord(_ word: String) {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.canSkip(word), !skippedWords.contains(where: { ClipStore.folded($0) == ClipStore.folded(word) })
        else { return }
        skippedWords.append(word)
    }
}
