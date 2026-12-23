import AppKit
import SwiftUI

/// Measures how well a button's symbol stands out from the button, from its picture.
@MainActor
enum SymbolContrast {
    private static let size = CGSize(width: 60, height: 40)
    private static let scale = 2

    /// `button` in the middle of a small picture, at the scale of a Retina display.
    static func image(of button: some View, isDark: Bool) -> NSBitmapImageRep? {
        let host = NSHostingView(
            rootView: button.frame(width: size.width, height: size.height)
                .background(Color(nsColor: .controlBackgroundColor)))
        host.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)
        image?.size = size
        if let image { host.cacheDisplay(in: host.bounds, to: image) }
        return image
    }

    /// The WCAG contrast of the symbol's strongest pixel with the button's fill, the most common
    /// colour around the middle.
    static func ratio(in image: NSBitmapImageRep) -> Double {
        let middle = CGPoint(x: image.pixelsWide / 2, y: image.pixelsHigh / 2)
        var luminances: [Double] = []
        for x in Int(middle.x) - 20..<Int(middle.x) + 20 {
            for y in Int(middle.y) - 14..<Int(middle.y) + 14 {
                if let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) { luminances.append(luminance(color)) }
            }
        }
        let counts = Dictionary(grouping: luminances) { $0 }.mapValues(\.count)
        guard let fill = counts.max(by: { $0.value < $1.value })?.key else { return 1 }
        return luminances.map { (max($0, fill) + 0.05) / (min($0, fill) + 0.05) }.max() ?? 1
    }

    private static func luminance(_ color: NSColor) -> Double {
        let linear = { (part: CGFloat) -> Double in
            part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent)
            + 0.0722 * linear(color.blueComponent)
    }
}
