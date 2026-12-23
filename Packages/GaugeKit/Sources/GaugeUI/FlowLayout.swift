import SwiftUI

/// Lays its subviews out left to right at their ideal sizes, wrapping to a new line when
/// the next one doesn't fit, with every line's views centred on the line. One wider than a whole
/// line gets the line's width.
public struct FlowLayout: Layout {
    private let spacing: CGFloat
    private let lineSpacing: CGFloat

    /// Creates a layout with `spacing` between the views of a line and `lineSpacing` between lines.
    public init(spacing: CGFloat = 8, lineSpacing: CGFloat = 8) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing
    }

    /// As wide as proposed, and as tall as the lines that takes.
    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(subviews, width: proposal.width ?? .infinity)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    /// Places the lines from the top, each from the left.
    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var lineTop = bounds.minY
        for line in arrange(subviews, width: bounds.width) {
            var left = bounds.minX
            for index in line.indices {
                let size = Self.size(of: subviews[index], in: bounds.width)
                subviews[index].place(
                    at: CGPoint(x: left, y: lineTop + (line.height - size.height) / 2), proposal: ProposedViewSize(size)
                )
                left += size.width + spacing
            }
            lineTop += line.height + lineSpacing
        }
    }

    /// One line: the indices of its subviews, its width and its height.
    private struct Line {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private static func size(of subview: LayoutSubview, in width: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        return ideal.width > width ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = []
        var line = Line()
        for index in subviews.indices {
            let size = Self.size(of: subviews[index], in: width)
            let needed = line.indices.isEmpty ? size.width : line.width + spacing + size.width
            if needed > width, !line.indices.isEmpty {
                lines.append(line)
                line = Line()
            }
            line.width = line.indices.isEmpty ? size.width : line.width + spacing + size.width
            line.height = max(line.height, size.height)
            line.indices.append(index)
        }
        if !line.indices.isEmpty { lines.append(line) }
        return lines
    }
}

/// Where a tile dropped on a strip of tiles lands.
public enum StripDrop {
    /// The index at which a tile dropped at `point` is inserted among tiles at `frames`, in
    /// reading order: after every tile on an earlier line, and after the tiles on the
    /// point's line whose centre is to its left.
    public static func index(at point: CGPoint, frames: [CGRect]) -> Int {
        frames.filter { frame in
            frame.maxY < point.y || (frame.minY <= point.y && point.y <= frame.maxY && frame.midX < point.x)
        }.count
    }
}
