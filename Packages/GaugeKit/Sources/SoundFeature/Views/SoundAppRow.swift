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
                Text(verbatim: app.name)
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

    private var volume: some View {
        let setting = app.setting
        let text = setting.isMuted ? SoundText.muted : AppAudioRules.percentText(setting.volume)
        return HStack(spacing: 8) {
            SoundSlider(
                value: setting.volume, maximum: AppAudioRules.maximumVolume, isMuted: setting.isMuted,
                label: Text("\(app.name) volume", bundle: .module), spokenValue: text
            ) { appAudio.setVolume(Self.snapped($0), app: app.id) }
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

    /// `volume`, or 100% when it is near, so it's easy to land exactly there.
    static func snapped(_ volume: Double) -> Double { abs(volume - 1) < 0.04 ? 1 : volume }

    /// The line under the app's name: why it has no slider, or the output it was sent to.
    static func caption(of app: AppAudioModel.App, outputs: [AudioDevice]) -> String? {
        if app.managesOwnAudio { return String(localized: "This app manages its own audio.", bundle: .module) }
        if !app.isControllable { return String(localized: "Volume control is off to prevent echo.", bundle: .module) }
        return outputs.first { $0.uid == app.setting.outputUID }?.name
    }

    /// How high the closed rows of `apps` are: all alike, so a drag maps straight to a place.
    static func height(of apps: [AppAudioModel.App], outputs: [AudioDevice]) -> CGFloat {
        8 + (apps.map { lineHeight(of: $0, outputs: outputs) }.max() ?? 0)
    }

    /// How high the row's first line is: the icon, or the name with a line under it.
    static func lineHeight(of app: AppAudioModel.App, outputs: [AudioDevice]) -> CGFloat {
        caption(of: app, outputs: outputs) == nil ? SoundAppIcon.size : 28
    }

    private static let sliderWidth: CGFloat = 104
}
