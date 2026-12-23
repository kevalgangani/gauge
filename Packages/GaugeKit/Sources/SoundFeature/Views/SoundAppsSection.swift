import GaugeCore
import GaugeUI
import SwiftUI

/// The App volume section: every app using audio with its volume, pinned ones first. A row opens to
/// what else can be done with the app. Closed rows are dragged into order.
struct SoundAppsSection: View {
    let appAudio: AppAudioModel
    /// The outputs an app can be sent to.
    let sound: SoundModel
    @Environment(\.disclosureSelection) private var selection

    var body: some View {
        Tile(title: SoundDropdown.mixer.title, qualifier: scale) {
            if !appAudio.isSupported {
                message(Text("Per-app volume needs macOS 14.2 or later.", bundle: .module))
            } else if appAudio.apps.isEmpty {
                message(Text("No apps are playing audio.", bundle: .module))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    rows(appAudio.apps.filter(\.isPinned))
                    rows(appAudio.apps.filter { !$0.isPinned })
                }
                if !appAudio.failedApps.isEmpty { failureNote }
            }
        }
    }

    /// "0 to 200%", what the sliders reach.
    private var scale: String? {
        guard appAudio.apps.contains(where: \.isControllable) else { return nil }
        let maximum = AppAudioRules.percentText(AppAudioRules.maximumVolume)
        return String(localized: "\(0.formatted()) to \(maximum)", bundle: .module)
    }

    private func message(_ text: Text) -> some View {
        text.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Rows

    /// One group of apps, pinned or not, in which the rows are dragged while none is open.
    @ViewBuilder private func rows(_ apps: [AppAudioModel.App]) -> some View {
        if !apps.isEmpty {
            DraggableRows(ids: apps.map(\.id), hasLines: false, isPaused: isAnyOpen) { id in
                if let app = apps.first(where: { $0.id == id }) { row(app).padding(.vertical, 4) }
            }
            .onMoveRow { appAudio.move(app: $0, to: $1) }
        }
    }

    private var isAnyOpen: Bool { appAudio.apps.contains { selection?.openID == SoundAppRow.rowID($0.id) } }

    private func row(_ app: AppAudioModel.App) -> some View {
        SoundAppRow(app: app, appAudio: appAudio, sound: sound)
            .contextMenu { SoundAppMenu(app: app, appAudio: appAudio) }
    }

    // MARK: Permission

    /// Shown when macOS refused to let Gauge have an app's audio.
    private var failureNote: some View {
        VStack(alignment: .leading, spacing: 4) {
            let names = appAudio.failedApps.formatted(.list(type: .and))
            WarningLabel(
                Text("Couldn't change \(names). Allow Gauge under System Audio Recording.", bundle: .module))
            Button {
                SoundSystemSettings.audioRecording.open()
            } label: {
                Text("Open Privacy & Security", bundle: .module)
            }
            .buttonStyle(.link)
        }
    }
}

/// What the right-click menu of a row has, and VoiceOver as actions, with what dragging does.
struct SoundAppMenu: View {
    let app: AppAudioModel.App
    let appAudio: AppAudioModel

    var body: some View {
        button(Text(app.isPinned ? "Unpin" : "Pin to Top", bundle: .module)) { appAudio.togglePin(app: app.id) }
        button(Text("Hide from List", bundle: .module)) { appAudio.hide(app: app.id) }
        let group = appAudio.apps.filter { $0.isPinned == app.isPinned }.map(\.id)
        if let index = group.firstIndex(of: app.id) {
            if index > 0 {
                button(Text("Move Up", bundle: .module)) { appAudio.move(app: app.id, to: index - 1) }
            }
            if index < group.count - 1 {
                button(Text("Move Down", bundle: .module)) { appAudio.move(app: app.id, to: index + 1) }
            }
        }
    }

    private func button(_ title: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) { title }
    }
}
