import AppKit
import SwiftUI

/// What a floating panel's parts lie on: the blurred desktop, as under menus, or a plain color when the
/// user wants nothing to show through.
public struct PanelBackground: View {
    /// How round its corners are: about as a window's.
    public static let radius: CGFloat = 16

    private let isSolid: Bool

    /// A plain color when `isSolid`, as with Reduce Transparency, and the blurred desktop otherwise.
    public init(isSolid: Bool) { self.isSolid = isSolid }

    /// The background, as large as the room it gets.
    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        Group {
            if isSolid {
                shape.fill(Color(nsColor: .windowBackgroundColor))
            } else {
                BlurredDesktop(radius: Self.radius)
            }
        }
        // A thin line keeps the edge visible where the desktop has the panel's own color.
        .overlay { shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1) }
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
        view.maskImage = Self.mask(radius)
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
