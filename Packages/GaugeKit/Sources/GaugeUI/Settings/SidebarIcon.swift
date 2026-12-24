import SwiftUI

/// A white symbol on a rounded square filled with a system colour, like the icons in the System Settings
/// sidebar. It is always solid, so the tiles read as one set, whether they stand for a page or for a menu
/// bar item.
///
/// The symbol stands in the exact middle, on displays without Retina too: the tile is 21 points wide, and
/// Gauge's symbols (``GaugeSymbol``) are 11 or 13, so there are 4 or 5 whole points of room on every side.
public struct SidebarIcon: View {
    static let side: CGFloat = 21

    let symbolName: String
    let tint: Color

    /// Creates an icon showing `symbolName` on a square filled with `tint`.
    public init(symbolName: String, tint: Color) {
        self.symbolName = symbolName
        self.tint = tint
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(tint.gradient)
            .frame(width: Self.side, height: Self.side)
            .overlay {
                GaugeSymbol(symbolName).foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}
