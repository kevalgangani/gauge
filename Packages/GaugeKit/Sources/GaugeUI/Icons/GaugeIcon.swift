import AppKit
import SwiftUI

/// Gauge's own line icons: Lucide outlines on a 24-unit grid, named `gauge.<what>`
/// (``outlines``). They are drawn as strokes in the current foreground style, so like
/// SF Symbols they follow the menu bar's light or dark text colour.
///
/// Any other symbol name is an SF Symbol and is drawn by the system: ``GaugeSymbol`` picks.
public enum GaugeIcon {
    /// One drawing command in grid units.
    enum Command {
        case move(CGFloat, CGFloat)
        case line(CGFloat, CGFloat)
        case curve(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)
        case close
    }

    /// The side of the grid the outlines are drawn on.
    static let grid: CGFloat = 24
    /// The stroke width on that grid.
    public static let gridLineWidth: CGFloat = 1.5

    /// Whether `name` is one of Gauge's own icons rather than an SF Symbol.
    public static func isGaugeIcon(_ name: String) -> Bool {
        outlines[name] != nil
    }

    /// The stroke width for an icon drawn `side` points square, `gridLineWidth` units wide on
    /// the 24-unit grid (1.5 by default).
    public static func lineWidth(forSide side: CGFloat, gridLineWidth: CGFloat = gridLineWidth) -> CGFloat {
        side * gridLineWidth / grid
    }

    /// The outline of `name` scaled into `rect` (its shorter side, centred), or nil when
    /// `name` isn't a Gauge icon.
    public static func path(named name: String, in rect: CGRect) -> Path? {
        guard let commands = outlines[name] else { return nil }
        let scale = min(rect.width, rect.height) / grid
        let origin = CGPoint(x: rect.midX - grid * scale / 2, y: rect.midY - grid * scale / 2)
        let point = { (gridX: CGFloat, gridY: CGFloat) in
            CGPoint(x: origin.x + gridX * scale, y: origin.y + gridY * scale)
        }
        var path = Path()
        for command in commands {
            switch command {
            case .move(let endX, let endY): path.move(to: point(endX, endY))
            case .line(let endX, let endY): path.addLine(to: point(endX, endY))
            case .curve(let firstX, let firstY, let secondX, let secondY, let endX, let endY):
                path.addCurve(
                    to: point(endX, endY), control1: point(firstX, firstY), control2: point(secondX, secondY))
            case .close: path.closeSubpath()
            }
        }
        return path
    }

    /// `name` as an image for a menu, which draws images but no shapes: one of Gauge's icons as
    /// a template, so it follows the menu's text colour, or the SF Symbol of that name.
    @MainActor public static func menuImage(_ name: String) -> Image {
        guard isGaugeIcon(name) else { return Image(systemName: name) }
        let image = NSImage(size: NSSize(width: menuSide, height: menuSide), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext, let path = path(named: name, in: rect) else {
                return false
            }
            context.addPath(path.cgPath)
            context.setLineWidth(lineWidth(forSide: menuSide))
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
            return true
        }
        image.isTemplate = true
        return Image(nsImage: image)
    }

    /// The side of a menu item's image.
    private static let menuSide: CGFloat = 16
}

/// A Gauge icon's outline as a shape, for stroking.
struct GaugeIconShape: Shape {
    let name: String

    func path(in rect: CGRect) -> Path {
        GaugeIcon.path(named: name, in: rect) ?? Path()
    }
}

/// A symbol by name: one of Gauge's line icons, stroked in the foreground style and filling
/// its frame, or else the SF Symbol of that name, resizable to its frame.
public struct GaugeSymbol: View {
    let name: String
    let gridLineWidth: CGFloat

    /// Creates the symbol `name`; a Gauge icon is stroked `gridLineWidth` units wide on its
    /// 24-unit grid (heavier for small icons on a coloured tile).
    public init(_ name: String, gridLineWidth: CGFloat = GaugeIcon.gridLineWidth) {
        self.name = name
        self.gridLineWidth = gridLineWidth
    }

    public var body: some View {
        if GaugeIcon.isGaugeIcon(name) {
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                GaugeIconShape(name: name)
                    .stroke(
                        style: StrokeStyle(
                            lineWidth: GaugeIcon.lineWidth(forSide: side, gridLineWidth: gridLineWidth),
                            lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .aspectRatio(1, contentMode: .fit)
        } else {
            Image(systemName: name).resizable().scaledToFit()
        }
    }
}
