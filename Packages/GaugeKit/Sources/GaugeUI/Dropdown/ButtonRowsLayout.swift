import SwiftUI

/// Places buttons over the whole width, each as wide as it asks plus an equal share of what is left in
/// its line. On one line while they fit, otherwise on as few lines as it takes, with much the same number
/// on each: in several languages the titles are too long for one line.
public struct ButtonRowsLayout: Layout {
    private let spacing: CGFloat

    /// Creates a layout with `spacing` between the buttons of a line and between lines.
    public init(spacing: CGFloat = 6) {
        self.spacing = spacing
    }

    /// The lines for buttons asking for `widths` in `width`: the fewest lines whose buttons all fit, the
    /// first ones taking the one more where they can't be alike. A button too wide for any line gets one
    /// to itself.
    static func lines(_ widths: [CGFloat], in width: CGFloat, spacing: CGFloat) -> [Range<Int>] {
        guard !widths.isEmpty else { return [] }
        for count in 1..<widths.count {
            let lines = split(widths.count, into: count)
            let fit = lines.allSatisfy { line in
                widths[line].reduce(0, +) + spacing * CGFloat(line.count - 1) <= width
            }
            if fit { return lines }
        }
        return split(widths.count, into: widths.count)
    }

    private static func split(_ count: Int, into lines: Int) -> [Range<Int>] {
        var start = 0
        return (0..<lines).map { line in
            let size = count / lines + (line < count % lines ? 1 : 0)
            defer { start += size }
            return start..<start + size
        }
    }

    /// As wide as proposed, and as tall as the lines that takes.
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let asked = sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0))
        let width = proposal.width ?? asked
        let lines = Self.lines(sizes.map(\.width), in: width, spacing: spacing)
        let heights = lines.map { sizes[$0].map(\.height).max() ?? 0 }
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(lines.count - 1, 0)))
    }

    /// Places the lines from the top.
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var top = bounds.minY
        for line in Self.lines(sizes.map(\.width), in: bounds.width, spacing: spacing) {
            let asked = sizes[line].map(\.width).reduce(0, +) + spacing * CGFloat(line.count - 1)
            let share = (bounds.width - asked) / CGFloat(line.count)
            let height = sizes[line].map(\.height).max() ?? 0
            var left = bounds.minX
            for index in line {
                let width = sizes[index].width + share
                subviews[index].place(
                    at: CGPoint(x: left, y: top), proposal: ProposedViewSize(width: width, height: height))
                left += width + spacing
            }
            top += height + spacing
        }
    }
}
