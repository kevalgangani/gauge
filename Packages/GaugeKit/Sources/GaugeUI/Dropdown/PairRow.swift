import SwiftUI

/// Two short readings side by side, such as this session's downloads and uploads, each a
/// ``ValueRow``. Pairs under each other line up.
public struct PairRow: View {
    /// A reading's label and value.
    public typealias Reading = (LocalizedStringResource, String?)

    private let first: Reading
    private let second: Reading?

    /// Creates a row from two labels with their values; a `nil` value shows "—". Leave out `second`
    /// for the last of an odd number of readings.
    public init(_ first: Reading, _ second: Reading? = nil) {
        self.first = first
        self.second = second
    }

    /// The row.
    public var body: some View {
        PairLayout {
            ValueRow(label: first.0, value: first.1)
            if let second { ValueRow(label: second.0, value: second.1) }
        }
    }
}

/// Gives each of two rows half the width, or one of them more when it needs it and the other has
/// room to spare.
private struct PairLayout: Layout {
    private static let spacing: CGFloat = 16

    private func widths(_ subviews: Subviews, in width: CGFloat) -> [CGFloat] {
        let half = (width - Self.spacing) / 2
        guard subviews.count == 2 else { return [half] }
        let asked = subviews.map { $0.sizeThatFits(.unspecified).width }
        var first = half
        if asked[0] > half {
            first = max(half, min(asked[0], width - Self.spacing - asked[1]))
        } else if asked[1] > half {
            first = min(half, max(asked[0], width - Self.spacing - asked[1]))
        }
        return [first, width - Self.spacing - first]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let ideal = (sizes.map(\.width).max() ?? 0) * 2 + Self.spacing
        return CGSize(width: proposal.width ?? ideal, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var start = bounds.minX
        for (subview, width) in zip(subviews, widths(subviews, in: bounds.width)) {
            subview.place(
                at: CGPoint(x: start, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            start += width + Self.spacing
        }
    }
}
