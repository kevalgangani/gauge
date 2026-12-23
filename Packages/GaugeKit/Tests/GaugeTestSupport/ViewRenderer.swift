import AppKit
import SwiftUI

/// Draws SwiftUI views to bitmaps, for every module's render tests.
///
/// It goes through a real hosting view, so AppKit-backed controls such as the segmented picker are
/// drawn too (`ImageRenderer` draws them as placeholders).
@MainActor
public enum ViewRenderer {
    private struct NoImage: Error {
        let name: String
    }

    /// Where the pictures go: the folder in GAUGE_RENDER_DIR; nil when it isn't set, for none.
    static var folder: URL? {
        ProcessInfo.processInfo.environment["GAUGE_RENDER_DIR"].map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// `view` at `width` points in the light or dark appearance, or nil if it can't be drawn.
    /// Without a `height`, the view takes its own.
    public static func image(
        of view: some View, width: CGFloat, height: CGFloat? = nil, isDark: Bool
    ) -> NSBitmapImageRep? {
        let root = view.frame(width: width, height: height)
            .environment(\.colorScheme, isDark ? .dark : .light)
        let host = NSHostingView(rootView: root)
        host.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        host.frame = CGRect(x: 0, y: 0, width: width, height: height ?? host.fittingSize.height)
        host.layoutSubtreeIfNeeded()
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: image)
        return image
    }

    /// Writes "<name>-light.png" and "<name>-dark.png" when GAUGE_RENDER_DIR is set.
    public static func write(
        _ view: some View, named name: String, width: CGFloat, height: CGFloat? = nil
    ) throws {
        guard let folder else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for isDark in [false, true] {
            let file = "\(name)-\(isDark ? "dark" : "light").png"
            guard
                let data = image(of: view, width: width, height: height, isDark: isDark)?
                    .representation(using: .png, properties: [:])
            else { throw NoImage(name: file) }
            try data.write(to: folder.appending(path: file))
        }
    }
}
