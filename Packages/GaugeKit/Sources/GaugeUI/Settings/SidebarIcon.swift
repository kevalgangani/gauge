import SwiftUI

/// A white symbol on a rounded square filled with a system colour, like the icons in the System Settings
/// sidebar. It is always solid, so the tiles read as one set, whether they stand for a page or for a menu
/// bar item.
public struct SidebarIcon: View {
    private static let side: CGFloat = 20
    /// The space every symbol is fitted into, so wide symbols (a memory module, a battery) and narrow ones
    /// (a thermometer) sit centred at about the same visual size. The margins are whole points, so the symbol
    /// doesn't round half a pixel off centre on 1x displays.
    private static let symbolBox = CGSize(width: 16, height: 14)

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
                GaugeSymbol(symbolName)
                    .fontWeight(.medium)
                    .frame(width: Self.symbolBox.width, height: Self.symbolBox.height)
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}
