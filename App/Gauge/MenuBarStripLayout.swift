import SwiftUI

/// The items of a ``MenuBarStrip`` in a row, which fades out at an edge where more of them are than fit.
struct MenuBarStripRow<Items: View>: View {
    var isCentred = false
    @ViewBuilder let items: Items
    /// The edges some items are past.
    @State private var cutEdges: Edge.Set = []
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        MenuBarStripLayout(isCentred: isCentred) {
            items
            // As long as all the items, to see how far they reach.
            Color.clear
                .onGeometryChange(for: Edge.Set.self) { [layoutDirection] in
                    MenuBarStripLayout.cutEdges(of: $0, layoutDirection)
                } action: {
                    cutEdges = $0
                }
                .layoutValue(key: MenuBarStripLayout.IsWholeRow.self, value: true)
        }
        .coordinateSpace(.named(MenuBarStripLayout.space))
        .mask {
            HStack(spacing: 0) {
                fade(.leading)
                Color.black
                fade(.trailing)
            }
        }
    }

    private func fade(_ edge: Edge) -> some View {
        // SwiftUI mirrors a gradient itself.
        LinearGradient(
            colors: [cutEdges.contains(Edge.Set(edge)) ? .clear : .black, .black],
            startPoint: edge == .leading ? .leading : .trailing, endPoint: edge == .leading ? .trailing : .leading
        )
        .frame(width: MenuBarStripLayout.fade)
    }
}

/// Places the items of a ``MenuBarStripRow``: at its end, as on the screen, or in the middle.
///
/// With more than fit, they run out at the leading end, like behind the notch, but never so far that the
/// item the page is about does.
struct MenuBarStripLayout: Layout {
    /// Set on the items the page is about.
    struct IsPagesOwn: LayoutValueKey {
        static let defaultValue = false
    }

    /// Set on the view that is given the place of all the items together.
    struct IsWholeRow: LayoutValueKey {
        static let defaultValue = false
    }

    /// Over how many points the row fades out.
    static let fade: CGFloat = 24
    /// The name of the strip's coordinate space.
    static let space = "MenuBarStrip"

    let isCentred: Bool
    private static let spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.filter { !$0[IsWholeRow.self] }.map { $0.sizeThatFits(.unspecified) }
        let height = max(sizes.map(\.height).max() ?? 0, MenuBarStripItem.height)
        return CGSize(width: proposal.width ?? Self.width(of: sizes), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let items = subviews.filter { !$0[IsWholeRow.self] }
        let sizes = items.map { $0.sizeThatFits(.unspecified) }
        let length = Self.width(of: sizes)
        let room = bounds.width - length
        var start = isCentred && room > 0 ? room / 2 : room
        if room < 0, let own = items.firstIndex(where: { $0[IsPagesOwn.self] }) {
            // Clear of the fade of those before it, unless it needs that space itself.
            let margin = own == 0 ? 0 : min(Self.fade, max(bounds.width - sizes[own].width, 0))
            start = max(start, margin - Self.width(of: Array(sizes[..<own]) + [.zero]))
        }
        for row in subviews where row[IsWholeRow.self] {
            row.place(
                at: CGPoint(x: bounds.minX + start, y: bounds.minY),
                proposal: ProposedViewSize(width: length, height: bounds.height))
        }
        for (subview, size) in zip(items, sizes) {
            subview.place(
                at: CGPoint(x: bounds.minX + start, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            start += size.width + Self.spacing
        }
    }

    /// The edges of the strip that its row of items, `row`, is past.
    static func cutEdges(of row: GeometryProxy, _ direction: LayoutDirection) -> Edge.Set {
        // The strip as the row sees it.
        guard let strip = row.bounds(of: .named(space)) else { return [] }
        let isCut = (left: strip.minX > 0.5, right: strip.maxX < row.size.width - 0.5)
        let isMirrored = direction == .rightToLeft
        var edges: Edge.Set = []
        if isMirrored ? isCut.right : isCut.left { edges.insert(.leading) }
        if isMirrored ? isCut.left : isCut.right { edges.insert(.trailing) }
        return edges
    }

    /// How long a row of `sizes` is.
    private static func width(of sizes: [CGSize]) -> CGFloat {
        sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(sizes.count - 1, 0))
    }
}
