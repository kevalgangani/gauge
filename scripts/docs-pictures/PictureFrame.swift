import AppKit
import GaugeTestSupport

/// Pictures for the README and the website, as things look on a screen: with rounded corners and a soft
/// shadow, on nothing, so they fit a light and a dark page.
@MainActor
enum PictureFrame {
    /// Around the picture, for the shadow, in points.
    private static let margin: CGFloat = 18

    /// What `window` shows, in its corners and shadow as above. The picture is as sharp as the screen, and it alone
    /// doesn't say how many of its pixels make a point.
    static func framed(_ window: NSWindow, corners: CGFloat?, isDark: Bool) -> NSBitmapImageRep? {
        let picture = WindowRenderer.image(of: window)
        picture?.size = window.frame.size
        return framed(picture, corners: corners, isDark: isDark)
    }

    /// `picture` with its corners rounded by `corners` points, or as they are, and its shadow.
    static func framed(_ picture: NSBitmapImageRep?, corners: CGFloat?, isDark: Bool) -> NSBitmapImageRep? {
        guard let picture, let image = picture.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            return nil
        }
        let scale = CGFloat(picture.pixelsWide) / picture.size.width
        let inset = margin * scale
        let size = CGSize(width: CGFloat(image.width) + 2 * inset, height: CGFloat(image.height) + 2 * inset)
        guard
            let context = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let place = CGRect(origin: CGPoint(x: inset, y: inset), size: CGSize(width: image.width, height: image.height))
        let outline = corners.map {
            CGPath(roundedRect: place, cornerWidth: $0 * scale, cornerHeight: $0 * scale, transform: nil)
        }
        let shade = CGColor(gray: 0, alpha: isDark ? 0.45 : 0.28)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -4 * scale), blur: 14 * scale, color: shade)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        if let outline {
            context.addPath(outline)
            context.clip()
        }
        context.draw(image, in: place)
        context.endTransparencyLayer()
        context.restoreGState()
        if let outline {
            // The hairline that macOS draws around a popover.
            context.addPath(outline)
            context.setStrokeColor(CGColor(gray: isDark ? 1 : 0, alpha: 0.18))
            context.setLineWidth(scale / 2)
            context.strokePath()
        }
        return context.makeImage().map(NSBitmapImageRep.init(cgImage:))
    }
}
