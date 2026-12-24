import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// Sound's groups on the Options tab: which output and which microphone come first, and what
/// happens to the volume.
struct SoundOptions: View {
    let model: SoundModel
    @Bindable var preferences: SoundPreferences
    let outputPriority: DevicePriorityModel
    let inputPriority: DevicePriorityModel
    /// Reads the devices, and changes nothing, when nothing has read them yet.
    let read: () -> Void

    var body: some View {
        SoundPrioritySection(priority: outputPriority)
            .onAppear(perform: read)
        SoundPrioritySection(priority: inputPriority)
        Section {
            volumeKeys
            headphones
            soundEffects
        } header: {
            Text("Volume", bundle: .module)
        }
    }

    @ViewBuilder private var volumeKeys: some View {
        Toggle(isOn: $preferences.finerVolumeSteps) {
            Text("Finer volume key steps", bundle: .module)
        }
        .help(Text("The volume keys move in quarter steps, as with Option-Shift held.", bundle: .module))
        if preferences.finerVolumeSteps, preferences.volumeKeysNeedPermission {
            PermissionRow(
                Text("Allow Gauge under Accessibility, then turn this off and on again.", bundle: .module),
                button: Text("Open Accessibility Settings", bundle: .module)
            ) { SoundSystemSettings.accessibility.open() }
        }
    }

    @ViewBuilder private var headphones: some View {
        Toggle(isOn: $preferences.lowersOnHeadphonesDisconnect) {
            Text("Lower volume when headphones disconnect", bundle: .module)
        }
        .help(Text("So the speakers don't play at the headphones' volume.", bundle: .module))
        if preferences.lowersOnHeadphonesDisconnect {
            SliderRow(
                title: Text("Lower to", bundle: .module), value: $preferences.disconnectVolume, in: 0...1, step: 0.05,
                text: Formatters.percent(preferences.disconnectVolume))
        }
    }

    private var soundEffects: some View {
        let chosen = Binding<String?>(
            get: { model.soundEffectsDevice?.uid },
            set: { uid in
                if let device = model.outputs.first(where: { $0.uid == uid }) { model.selectSoundEffects(device) }
            })
        return SettingsPicker(selection: chosen) {
            ForEach(model.outputs) { device in
                Text(verbatim: device.name).tag(Optional(device.uid))
            }
        } label: {
            Text("Play sound effects through", bundle: .module)
        }
        .help(Text("Alert sounds and interface sounds.", bundle: .module))
    }
}

/// A priority list: the switch, and the devices in order, the first connected one being used.
struct SoundPrioritySection: View {
    @Bindable var priority: DevicePriorityModel

    private var isForOutputs: Bool { priority.scope == .output }

    var body: some View {
        Section {
            Toggle(isOn: $priority.isEnabled) { Text("Choose by priority", bundle: .module) }
                .help(explanation)
            if !priority.entries.isEmpty { list }
        } header: {
            isForOutputs
                ? Text("Output priority", bundle: .module) : Text("Microphone priority", bundle: .module)
        } footer: {
            rule
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var rule: Text {
        isForOutputs
            ? Text("The first output in the list that is connected is used.", bundle: .module)
            : Text("The first microphone in the list that is connected is used.", bundle: .module)
    }

    private var explanation: Text {
        isForOutputs
            ? Text(
                "When an output connects or disconnects, the first one below that is connected is used.",
                bundle: .module)
            : Text(
                "When a microphone connects or disconnects, the first one below that is connected is used.",
                bundle: .module)
    }

    private var list: some View {
        ReorderableList(
            ids: priority.entries.map(\.uid), rowHeight: 34, onMove: { priority.move($0, to: $1) },
            onRemove: { priority.remove($0) },
            // One that is connected would come back at once.
            canRemove: { !priority.connected.contains($0) }, name: name, row: row)
    }

    private func row(_ uid: String) -> some View {
        HStack(spacing: 8) {
            Text(rank(of: uid), format: .number).monospacedDigit().foregroundStyle(.secondary)
            name(uid)
                .lineLimit(1)
                .foregroundStyle(priority.connected.contains(uid) ? .primary : .secondary)
            Spacer(minLength: 4)
            state(of: uid).font(.callout)
        }
    }

    private func name(_ uid: String) -> Text {
        Text(verbatim: priority.entries.first { $0.uid == uid }?.name ?? uid)
    }

    private func rank(of uid: String) -> Int {
        (priority.entries.firstIndex { $0.uid == uid } ?? 0) + 1
    }

    @ViewBuilder private func state(of uid: String) -> some View {
        if uid == priority.currentUID {
            Text("In use", bundle: .module).foregroundStyle(.tint)
        } else if !priority.connected.contains(uid) {
            Text("Not connected", bundle: .module).foregroundStyle(.secondary)
        }
    }
}
