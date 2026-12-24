import GaugeUI
import SwiftUI
import SystemKit

/// One app: its icon and name, its slider to 200% and the percent, which can be typed. It opens to
/// ``SoundAppDetail``.
struct SoundAppRow: View {
    let app: AppAudioModel.App
    let appAudio: AppAudioModel
    /// The outputs it can play through.
    let sound: SoundModel

    var body: some View {
        DisclosureRow(id: Self.rowID(app.id), trailingHasControls: true) {
            label
        } trailing: {
            if app.isControllable { volume }
        } detail: {
            SoundAppDetail(app: app, appAudio: appAudio, sound: sound)
        }
    }

    private var label: some View {
        HStack(spacing: 8) {
            SoundAppIcon(app: app).frame(width: SoundDeviceRow.iconSize)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: app.name).rowName()
                if let caption = Self.caption(of: app, outputs: sound.outputs) {
                    Text(verbatim: caption).font(.caption).foregroundStyle(.secondary).minimumScaleFactor(0.85)
                }
            }
        }
        .help(Text(verbatim: app.name))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenName)
        .accessibilityActions { SoundAppMenu(app: app, appAudio: appAudio) }
    }

    private var spokenName: Text {
        let name = app.isPlaying ? String(localized: "\(app.name), playing", bundle: .module) : app.name
        guard let caption = Self.caption(of: app, outputs: sound.outputs) else { return Text(verbatim: name) }
        return Text("\(name), \(caption)", bundle: .module)
    }

    /// The app's own volume; there is none once the app is off the list.
    private var level: SoundLevel {
        SoundLevel(
            id: { [id = app.id] in appAudio.apps.contains { $0.id == id } ? id : nil },
            volume: { appAudio.setting(app.id).volume }, set: { appAudio.setVolume($0, app: app.id) })
    }

    private var volume: some View {
        let setting = app.setting
        let text = setting.isMuted ? SoundText.muted : AppAudioRules.percentText(setting.volume)
        return HStack(spacing: 8) {
            SoundSlider(
                level: level, maximum: AppAudioRules.maximumVolume, isMuted: setting.isMuted,
                label: Text("\(app.name) volume", bundle: .module), spokenValue: text
            )
            .frame(width: Self.sliderWidth)
            SoundPercentField(
                value: setting.volume, maximum: AppAudioRules.maximumVolume * 100, text: text,
                label: Text("Type a volume for \(app.name)", bundle: .module)
            ) { appAudio.setVolume($0, app: app.id, typed: true) }
            .foregroundStyle(setting.isMuted ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            .soundVolumeColumn()
        }
    }
}

extension SoundAppRow {
    /// The id of the row of the app `id` among all rows of the dropdown that open.
    static func rowID(_ id: String) -> String { "sound.app:\(id)" }

    /// The line under the app's name: why it has no slider, or the output it was sent to.
    static func caption(of app: AppAudioModel.App, outputs: [AudioDevice]) -> String? {
        if app.managesOwnAudio { return String(localized: "This app manages its own audio.", bundle: .module) }
        if !app.isControllable { return String(localized: "Volume control is off to prevent echo.", bundle: .module) }
        return outputs.first { $0.uid == app.setting.outputUID }?.name
    }

    private static let sliderWidth: CGFloat = 104
}
