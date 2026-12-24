import SwiftUI

/// A white symbol on a rounded square filled with a system colour, like the icons in the System Settings
/// sidebar. It is always an outline, so the tiles read as one set, whether they stand for a page or for a menu
/// bar item.
public struct SidebarIcon: View {
    private static let side: CGFloat = 20
    /// The square every symbol is fitted into, so wide symbols (a memory chip, a battery) and narrow ones
    /// (a thermometer) sit centred at the same visual size. The margin is a whole point on each side, so
    /// the symbol doesn't round half a pixel off centre on 1x displays.
    private static let symbolBox: CGFloat = 14

    let symbolName: String
    let tint: Color

    /// Creates an icon showing `symbolName` on a square filled with `tint`.
    public init(symbolName: String, tint: Color) {
        self.symbolName = symbolName
        self.tint = tint
    }

    /// The outlined form of a symbol that the menu bar may have filled.
    static func outline(of symbolName: String) -> String {
        symbolName.hasSuffix(filled) ? String(symbolName.dropLast(filled.count)) : symbolName
    }

    private static let filled = ".fill"

    public var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(tint.gradient)
            .frame(width: Self.side, height: Self.side)
            .overlay {
                GaugeSymbol(Self.outline(of: symbolName), gridLineWidth: 2)
                    .fontWeight(.medium)
                    .frame(width: Self.symbolBox, height: Self.symbolBox)
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}
