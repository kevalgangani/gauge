import SwiftUI

/// Rows in columns of one width, filled line by line: the second row stands beside the first.
///
/// Asked for its own width it says how much its widest row needs in every column, so `ViewThatFits` can
/// tell whether there is room for that many.
struct ColumnsLayout: Layout {
    /// The space between two columns.
    static let spacing: CGFloat = 20

    let count: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let needed = (sizes.map(\.width).max() ?? 0) * CGFloat(count) + Self.spacing * CGFloat(count - 1)
        return CGSize(width: proposal.width ?? needed, height: lineHeights(of: sizes).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = (bounds.width - Self.spacing * CGFloat(count - 1)) / CGFloat(count)
        let heights = lineHeights(of: subviews.map { $0.sizeThatFits(.unspecified) })
        var top = bounds.minY
        for (line, height) in heights.enumerated() {
            for column in 0..<count where line * count + column < subviews.count {
                subviews[line * count + column].place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * (width + Self.spacing), y: top),
                    proposal: ProposedViewSize(width: width, height: height))
            }
            top += height
        }
    }

    /// How high each line is: as its highest row.
    private func lineHeights(of sizes: [CGSize]) -> [CGFloat] {
        stride(from: 0, to: sizes.count, by: count).map { start in
            sizes[start..<min(start + count, sizes.count)].map(\.height).max() ?? 0
        }
    }
}
