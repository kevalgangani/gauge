import AppKit
import GaugeTestSupport
import SwiftUI

/// Measures how well a button's symbol stands out from the button, from its picture.
@MainActor
enum SymbolContrast {
    /// `button` in the middle of a small picture.
    static func image(of button: some View, isDark: Bool) -> NSBitmapImageRep? {
        ViewRenderer.image(
            of: button.frame(width: 60, height: 40).background(Color(nsColor: .controlBackgroundColor)), width: 60,
            height: 40, isDark: isDark)
    }

    /// The WCAG contrast of the symbol's strongest pixel with the button's fill, the most common
    /// colour around the middle.
    static func ratio(in image: NSBitmapImageRep) -> Double {
        let middle = CGPoint(x: image.pixelsWide / 2, y: image.pixelsHigh / 2)
        var luminances: [Double] = []
        for x in Int(middle.x) - 20..<Int(middle.x) + 20 {
            for y in Int(middle.y) - 14..<Int(middle.y) + 14 {
                if let color = image.pixelColor(x: x, y: y) { luminances.append(luminance(color)) }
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
