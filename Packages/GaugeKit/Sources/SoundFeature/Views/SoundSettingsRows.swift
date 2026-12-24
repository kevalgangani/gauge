import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// Which apps the dropdown lists, in the group "Contents" of the Dropdown tab.
struct SoundAppListRows: View {
    @Bindable var appAudio: AppAudioModel

    var body: some View {
        Toggle(isOn: $appAudio.hidesInactiveApps) {
            Text("Hide apps that aren't playing", bundle: .module)
            Text("Pinned apps and apps you changed stay listed.", bundle: .module)
        }
        let hidden = appAudio.hiddenApps.sortedByName(\.value, id: \.key)
        if hidden.isEmpty {
            LabeledContent {
                Text("None", bundle: .module)
            } label: {
                Text("Hidden apps", bundle: .module)
                Text("To hide an app, click it in the dropdown, then Hide. It plays as usual.", bundle: .module)
            }
        }
        ForEach(hidden, id: \.key) { id, name in
            LabeledContent {
                Button {
                    appAudio.show(app: id)
                } label: {
                    Text("Show", bundle: .module)
                }
                .accessibilityLabel(Text("Show \(name)", bundle: .module))
            } label: {
                Text("\(name) is hidden", bundle: .module)
                Text("Hidden apps play as usual.", bundle: .module)
            }
        }
    }
}

/// The outputs that Next Sound Output moves between, below its shortcut.
struct SoundNextOutputRow: View {
    let outputs: [AudioDevice]
    let preferences: SoundPreferences

    var body: some View {
        LabeledContent {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { boxes }
                VStack(alignment: .leading, spacing: 6) { boxes }
            }
        } label: {
            Text("It moves between", bundle: .module)
            Text("With none ticked, it moves between every output.", bundle: .module)
        }
    }

    private var boxes: some View {
        ForEach(outputs) { device in
            Toggle(isOn: isTicked(device.uid)) { Text(verbatim: device.name).lineLimit(1) }
                .toggleStyle(.checkbox)
        }
    }

    private func isTicked(_ uid: String) -> Binding<Bool> {
        Binding(
            get: { preferences.cycleOutputs.contains(uid) },
            set: { isOn in
                preferences.cycleOutputs.removeAll { $0 == uid }
                if isOn { preferences.cycleOutputs.append(uid) }
            })
    }
}

/// Whether a call app can turn Mic Mute off, below its shortcut.
struct SoundMicMuteRow: View {
    @Bindable var microphone: MicrophoneModel

    var body: some View {
        Toggle(isOn: $microphone.allowsCallAppsToUnmute) {
            Text("Let call apps turn off Mic Mute", bundle: .module)
        }
        .help(
            Text(
                """
                Unmuting in a call app's own controls turns Mic Mute off everywhere. Changing the input volume \
                isn't enough, unless the microphone can only be muted by its volume.
                """, bundle: .module))
    }
}
