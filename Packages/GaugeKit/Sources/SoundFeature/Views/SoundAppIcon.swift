import AppKit
import SwiftUI

/// An app's icon, greyed while the app is muted, with a green dot while it plays.
struct SoundAppIcon: View {
    let app: AppAudioModel.App

    /// The side of the icon.
    static let size: CGFloat = 20
    private static let dot: CGFloat = 7

    var body: some View {
        Group {
            if let url = app.bundleURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false)))
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "app.fill").resizable().foregroundStyle(.secondary)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .saturation(app.setting.isMuted ? 0 : 1)
        .opacity(app.setting.isMuted ? 0.5 : 1)
        .overlay(alignment: .bottomTrailing) {
            if app.isPlaying && !app.setting.isMuted {
                Circle()
                    .fill(.green)
                    .overlay { Circle().strokeBorder(.background, lineWidth: 1.5) }
                    .frame(width: Self.dot, height: Self.dot)
                    .offset(x: 2, y: 2)
            }
        }
        .accessibilityHidden(true)
    }
}
