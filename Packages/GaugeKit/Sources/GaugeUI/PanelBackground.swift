import AppKit
import SwiftUI

/// What a floating panel's parts lie on: the blurred desktop, as under menus, or a plain color when the
/// user wants nothing to show through.
public struct PanelBackground: View {
    /// How round its corners are: about as a window's.
    public static let radius: CGFloat = 16

    /// How much of the window color lies over the blur in the dark look of a dense one. Glass is a good deal lighter
    /// than its ground there, and white names on it need 4.5:1 also over a white desktop.
    private static let density = 0.88

    private let isSolid: Bool
    private let isDense: Bool
    private let fillsWindow: Bool
    @Environment(\.colorScheme) private var scheme

    /// A plain color when `isSolid`, as with Reduce Transparency, and the blurred desktop otherwise. `isDense` lets
    /// less of the desktop through in the dark look, for a panel with controls on glass. With `fillsWindow` it has no
    /// round corners and no edge of its own, for a window with a title bar, which macOS gives both.
    public init(isSolid: Bool, isDense: Bool = false, fillsWindow: Bool = false) {
        (self.isSolid, self.isDense, self.fillsWindow) = (isSolid, isDense, fillsWindow)
    }

    /// The background, as large as the room it gets.
    public var body: some View {
        let radius = fillsWindow ? 0 : Self.radius
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if isSolid {
                shape.fill(Color(nsColor: .windowBackgroundColor))
            } else {
                BlurredDesktop(radius: radius)
                if isDense, scheme == .dark {
                    shape.fill(Color(nsColor: .windowBackgroundColor).opacity(Self.density))
                }
            }
        }
        // A thin line keeps the edge visible where the desktop has the panel's own color.
        .overlay { if !fillsWindow { shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1) } }
        .accessibilityHidden(true)
    }
}

/// AppKit's own blur. SwiftUI's materials take on the look of a window that isn't in use, which
/// these panels never are to it: another app stays the active one.
private struct BlurredDesktop: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        if radius > 0 { view.maskImage = Self.mask(radius) }
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

    /// A rounded square that stretches in the middle. The window's shadow follows it.
    private static func mask(_ radius: CGFloat) -> NSImage {
        let side = 2 * radius + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
