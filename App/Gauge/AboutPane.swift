import AppKit
import GaugeUI
import SwiftUI

/// The app's icon, name and version, its updates, what is new, its source and licence, what it is built
/// with, and Quit.
struct AboutPane: View {
    @Environment(\.openURL) private var openURL
    @State private var isShowingPackages = false
    /// Where the source code lives. Placeholder until the repository is public.
    static let sourceURL = URL(string: "https://github.com/kevalgangani/gauge")
    /// The form for a word or a translation that is wrong.
    static let wordReportURL = URL(
        string: "https://github.com/kevalgangani/gauge/issues/new?template=translation.yml")
    /// What every version brought, newest first.
    static let releasesURL = sourceURL?.appending(path: "releases")
    private static let iconSide: CGFloat = 98
    /// Space between the icon, name and version lines.
    private static let lineSpacing: CGFloat = 6

    /// The side, in pixels, the icon is rendered at: the shown size at 2x, with room to spare.
    private static let iconRenderSide: CGFloat = 256

    /// The app's icon as Finder shows it, from the bundle on disk; the running app's icon
    /// when the bundle can't be found. (The bundle has both `AppIcon.icon` for macOS 26 and
    /// the asset-catalog icon for macOS 14–15; Icon Services picks the right one.)
    ///
    /// Icon Services hands back an image that draws lazily, and SwiftUI draws its generic
    /// placeholder instead, so the icon is rendered to a bitmap first.
    static func appIcon(bundlePath: String = Bundle.main.bundlePath) -> NSImage {
        guard FileManager.default.fileExists(atPath: bundlePath) else { return NSApp.applicationIconImage }
        let icon = NSWorkspace.shared.icon(forFile: bundlePath)
        let size = NSSize(width: iconRenderSide, height: iconRenderSide)
        var rect = NSRect(origin: .zero, size: size)
        guard let bitmap = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return icon }
        return NSImage(cgImage: bitmap, size: size)
    }

    var body: some View {
        Form {
            // In a heading, which stands on the page itself, without a card.
            UpdatesSettingsSection { identity }
            Section {
                if let url = Self.releasesURL {
                    LabeledContent("What's new") {
                        Button("Open") { openURL(url) }
                            .accessibilityLabel("Open What's New")
                            .centeredInFormRow()
                    }
                }
                if let url = Self.sourceURL {
                    LabeledContent("Source code") {
                        Button("Open GitHub") { openURL(url) }
                            .centeredInFormRow()
                    }
                }
                if let url = Self.wordReportURL {
                    LabeledContent("Wrong word or translation") {
                        Button("Report") { openURL(url) }
                            .accessibilityLabel("Report a wrong word or translation")
                            .centeredInFormRow()
                    }
                }
                LabeledContent("Licence") { Text(verbatim: "MIT") }
                LabeledContent("Open-source packages") {
                    Button("Show") { isShowingPackages = true }
                        .accessibilityLabel("Show Open-Source Packages")
                        .centeredInFormRow()
                        .sheet(isPresented: $isShowingPackages) { OpenSourceSheet() }
                }
            } footer: {
                Button("Quit Gauge") { NSApp.terminate(nil) }
                    .help("Quitting removes Gauge from the menu bar.")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
            }
        }
        .formStyle(.grouped)
    }

    private var identity: some View {
        VStack(spacing: Self.lineSpacing) {
            Image(nsImage: Self.appIcon())
                .resizable()
                .frame(width: Self.iconSide, height: Self.iconSide)
                .accessibilityHidden(true)
            Text(verbatim: "Gauge")
                .font(.title.bold())
                .foregroundStyle(.primary)
            Text("Version \(Self.version) (\(Self.build))")
                .font(.body)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 20)
    }

    /// The marketing version, or "—" when the bundle has none.
    static var version: String { infoString("CFBundleShortVersionString") }
    private static var build: String { infoString("CFBundleVersion") }

    private static func infoString(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "—"
    }
}
