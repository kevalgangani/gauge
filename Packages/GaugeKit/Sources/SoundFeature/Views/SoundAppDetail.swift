import GaugeUI
import SwiftUI
import SystemKit

/// What opening an app's row shows: Mute, Pin to Top and Hide, the outputs it can play through, and
/// Reset once something was changed. For a call app also why its volume control is off.
struct SoundAppDetail: View {
    let app: AppAudioModel.App
    let appAudio: AppAudioModel
    /// The outputs it can play through.
    let sound: SoundModel
    @Environment(\.disclosureSelection) private var selection
    @Environment(\.macKind) private var mac

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if app.kind == .callApp { callApp }
            buttons
            if app.isControllable {
                playThrough
                if app.setting != .standard { resetButton }
            }
        }
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: 6) {
            if app.isControllable {
                button(Text(app.setting.isMuted ? "Unmute" : "Mute", bundle: .module)) {
                    appAudio.toggleMute(app: app.id)
                }
            }
            button(Text(app.isPinned ? "Unpin" : "Pin to Top", bundle: .module)) { appAudio.togglePin(app: app.id) }
            button(Text("Hide", bundle: .module)) {
                selection?.close()
                appAudio.hide(app: app.id)
            }
        }
        .controlSize(.small)
    }

    private var resetButton: some View {
        button(Text("Reset to 100% and Default Output", bundle: .module)) { appAudio.reset(app: app.id) }
            .controlSize(.small)
    }

    /// As wide as its place, and never narrower than its title.
    private func button(_ title: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) { title.lineLimit(1).fixedSize().frame(maxWidth: .infinity) }
    }

    // MARK: Outputs

    private var playThrough: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Play through", bundle: .module).foregroundStyle(.secondary).padding(.bottom, 2)
            SoundDeviceRow(
                name: String(localized: "Default Output", bundle: .module), symbol: "speaker.wave.2.fill",
                isSelected: app.setting.outputUID == nil, size: .compact
            ) { appAudio.setOutput(nil, app: app.id) }
            ForEach(sound.outputs) { device in
                SoundDeviceRow(
                    device, symbol: sound.symbol(for: device, on: mac),
                    isSelected: app.setting.outputUID == device.uid, size: .compact
                ) { appAudio.setOutput(device.uid, app: app.id) }
            }
            if isOutputMissing { missingOutput.padding(.top, 4) }
        }
    }

    private var missingOutput: some View {
        note(
            Text(
                "The output chosen for this app isn't connected. It plays through the default output until it's back.",
                bundle: .module))
    }

    /// Whether the app's chosen output is unplugged, so it plays through the default for now.
    private var isOutputMissing: Bool {
        guard let chosen = app.setting.outputUID else { return false }
        return !sound.outputs.contains { $0.uid == chosen }
    }

    private func note(_ text: Text) -> some View {
        text.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Call apps

    /// Why the app's volume control is off, or a reminder while it is on, and the switch.
    private var callApp: some View {
        VStack(alignment: .leading, spacing: 6) {
            note(
                Text(
                    app.allowsControl
                        ? "Turn this off before sharing audio in a call, or others may hear an echo."
                        : "Volume control is off so that people on a call don't hear an echo when you share audio.",
                    bundle: .module))
            let isAllowed = Binding(
                get: { app.allowsControl },
                set: { if $0 != app.allowsControl { appAudio.toggleCallAppControl(app: app.id) } })
            SwitchRow(Text("Allow volume control", bundle: .module), isOn: isAllowed)
        }
    }
}
