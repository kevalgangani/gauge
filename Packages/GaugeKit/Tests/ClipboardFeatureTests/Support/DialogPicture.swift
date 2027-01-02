import AppKit

extension NSBitmapImageRep {
    /// The picture of a dialog in the middle of `page`, on about the color that its glass has there.
    func laid(on page: NSBitmapImageRep, isDark: Bool) -> NSBitmapImageRep? {
        guard let context = NSGraphicsContext(bitmapImageRep: page) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let scale = page.size.width / CGFloat(page.pixelsWide)
        let size = CGSize(width: CGFloat(pixelsWide) * scale, height: CGFloat(pixelsHigh) * scale)
        let frame = CGRect(
            x: (page.size.width - size.width) / 2, y: (page.size.height - size.height) / 2, width: size.width,
            height: size.height)
        let corner = size.width / 10
        NSBezierPath(roundedRect: frame, xRadius: corner, yRadius: corner).addClip()
        NSColor(white: isDark ? 0.17 : 0.96, alpha: 1).setFill()
        frame.fill()
        draw(
            in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        context.flushGraphics()
        return page
    }

    /// Draws this at the left of `page`, `height` points from its bottom, on about the color of a dialog.
    func place(on page: NSBitmapImageRep, at height: CGFloat, isDark: Bool) {
        guard let context = NSGraphicsContext(bitmapImageRep: page) else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let scale = page.size.width / CGFloat(page.pixelsWide)
        let frame = CGRect(
            x: 0, y: height, width: CGFloat(pixelsWide) * scale, height: CGFloat(pixelsHigh) * scale)
        NSColor(white: isDark ? 0.17 : 0.96, alpha: 1).setFill()
        frame.fill()
        draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        context.flushGraphics()
    }
}
