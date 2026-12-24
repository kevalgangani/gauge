import AppKit
import SwiftUI

/// Draws SwiftUI views to bitmaps, for every module's render tests.
///
/// It goes through a real hosting view, so AppKit-backed controls such as the segmented picker are
/// drawn too (`ImageRenderer` draws them as placeholders). Pictures have two pixels to a point, as
/// on a Retina display, and sRGB colours, whatever screen the tests run on.
@MainActor
public enum ViewRenderer {
    private struct NoImage: Error {
        let name: String
    }

    private static let scale: CGFloat = 2

    /// Where the pictures go: the folder in GAUGE_RENDER_DIR; nil when it isn't set, for none.
    nonisolated static var folder: URL? {
        ProcessInfo.processInfo.environment["GAUGE_RENDER_DIR"].map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// Whether pictures are written, for a test that does nothing else.
    public nonisolated static var writes: Bool { folder != nil }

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
        return image(of: host)
    }

    /// `view` as it draws itself now, for one in the middle of something, such as a drag.
    public static func image(of view: NSView) -> NSBitmapImageRep? {
        let size = view.bounds.size
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int((size.width * scale).rounded(.up)),
            pixelsHigh: Int((size.height * scale).rounded(.up)), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: .sRGB)
        guard let image else { return nil }
        image.size = size
        view.cacheDisplay(in: view.bounds, to: image)
        return image
    }

    /// Writes "<name>-light.png" and "<name>-dark.png" when GAUGE_RENDER_DIR is set.
    public static func write(
        _ view: some View, named name: String, width: CGFloat, height: CGFloat? = nil
    ) throws {
        guard folder != nil else { return }
        for isDark in [false, true] {
            try save(image(of: view, width: width, height: height, isDark: isDark), named: name, isDark: isDark)
        }
    }

    /// Writes `image` as "<name>-light.png" or "<name>-dark.png" when GAUGE_RENDER_DIR is set.
    public static func save(_ image: NSBitmapImageRep?, named name: String, isDark: Bool) throws {
        guard let folder else { return }
        let file = "\(name)-\(isDark ? "dark" : "light").png"
        guard let data = image?.representation(using: .png, properties: [:]) else { throw NoImage(name: file) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appending(path: file))
    }
}
