import AppKit
import SwiftUI

/// An SF Symbol cut out of its picture: most have more space on one side than on the other.
@MainActor struct SystemSymbol {
    /// The drawing and nothing around it, larger than it is shown.
    let drawing: CGImage

    /// The symbol, filled where there is such a form, or nil when macOS has none of that name.
    static func named(_ name: String) -> SystemSymbol? {
        if let known = known[name] { return known }
        let image =
            NSImage(systemSymbolName: name + ".fill", accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: name, accessibilityDescription: nil)
        let configuration = NSImage.SymbolConfiguration(pointSize: 72, weight: .medium)
        guard let image = image?.withSymbolConfiguration(configuration), let drawing = cutOut(image) else { return nil }
        let symbol = SystemSymbol(drawing: drawing)
        known[name] = symbol
        return symbol
    }

    private static var known: [String: SystemSymbol] = [:]

    /// The drawing in the foreground style, as large as fits `size`.
    func view(fitting size: CGSize) -> some View {
        let ink = CGSize(width: drawing.width, height: drawing.height)
        let scale = min(size.width / ink.width, size.height / ink.height)
        return Image(decorative: drawing, scale: 1)
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .frame(width: ink.width * scale, height: ink.height * scale)
    }

    private static func cutOut(_ image: NSImage) -> CGImage? {
        let wide = Int(image.size.width.rounded(.up))
        let high = Int(image.size.height.rounded(.up))
        guard wide > 0, high > 0, let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: CGRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = context.data else { return nil }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var ink = CGRect.null
        for row in 0..<high {
            for column in 0..<wide where bytes[(row * wide + column) * 4 + 3] > 96 {
                ink = ink.union(CGRect(x: column, y: row, width: 1, height: 1))
            }
        }
        return ink.isNull ? nil : context.makeImage()?.cropping(to: ink)
    }
}
