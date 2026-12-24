import AppKit
import SwiftUI

extension Color {
    /// `color` mixed with white, for something that would not stand out in the colour itself. It follows the
    /// user's accent colour, light, dark and Increase Contrast, as `color` does.
    static func lighter(_ color: NSColor, by fraction: CGFloat) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                var lighter = color
                appearance.performAsCurrentDrawingAppearance {
                    lighter = color.usingColorSpace(.sRGB)?.blended(withFraction: fraction, of: .white) ?? color
                }
                return lighter
            })
    }
}
