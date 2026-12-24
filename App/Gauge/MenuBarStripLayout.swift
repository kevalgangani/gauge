import SwiftUI

/// The items of a ``MenuBarStrip`` in a row: at its end, as on the screen, or in the middle.
///
/// With more than fit, they run out at the leading end, like behind the notch, but never so far that the
/// item the page is about does.
struct MenuBarStripLayout: Layout {
    /// Set on the items the page is about.
    struct IsPagesOwn: LayoutValueKey {
        static let defaultValue = false
    }

    let isCentred: Bool
    private static let spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let height = max(sizes.map(\.height).max() ?? 0, MenuBarStripItem.height)
        return CGSize(width: proposal.width ?? Self.width(of: sizes), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let room = bounds.width - Self.width(of: sizes)
        var start = isCentred && room > 0 ? room / 2 : room
        if let own = subviews.firstIndex(where: { $0[IsPagesOwn.self] }) {
            start = max(start, -Self.width(of: Array(sizes[..<own]) + [.zero]))
        }
        if room > 0 { start = min(start, room) }
        for (subview, size) in zip(subviews, sizes) {
            subview.place(
                at: CGPoint(x: bounds.minX + start, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            start += size.width + Self.spacing
        }
    }

    /// How long a row of `sizes` is.
    private static func width(of sizes: [CGSize]) -> CGFloat {
        sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(sizes.count - 1, 0))
    }
}
