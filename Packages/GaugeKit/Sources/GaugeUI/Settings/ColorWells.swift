import AppKit
import GaugeCore
import SwiftUI

/// The colours of a dropdown on its page in Settings, each a ``ColorWell`` over its name.
///
/// They stand in columns of one width, so the wells of a second line are under those of the first. When the
/// names have no room beside each other in full, those of two words take two lines.
public struct ColorWells: View {
    private let wells: [DropdownColorWell]
    private let color: (DropdownColorWell) -> Binding<RGBAColor?>

    /// Creates the wells. `color` gives each one's own colour, nil for its default.
    public init(_ wells: [DropdownColorWell], color: @escaping (DropdownColorWell) -> Binding<RGBAColor?>) {
        self.wells = wells
        self.color = color
    }

    /// The wells.
    public var body: some View {
        let names = wells.map { String(localized: $0.title) }
        ViewThatFits(in: .horizontal) {
            EvenColumns(minimum: Self.width(of: names), count: wells.count) { cells }
            EvenColumns(minimum: Self.width(of: names.flatMap { $0.components(separatedBy: " ") })) { cells }
        }
    }

    private var cells: some View {
        ForEach(wells) { well in
            VStack(spacing: 3) {
                ColorWell(well.title, color: color(well), standard: well.defaultColor)
                Text(well.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .accessibilityHidden(true)
            }
        }
    }

    /// The widest of `texts` as drawn, or of a well.
    private static func width(of texts: [String]) -> CGFloat {
        let font = NSFont.preferredFont(forTextStyle: .caption1)
        return texts.map { ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 1 }
            .reduce(wellWidth, max)
    }

    private static let wellWidth: CGFloat = 48
}

/// Cells in columns of one width, each at least `minimum` wide and centred in its column: `count` of them, or
/// as many as fit.
struct EvenColumns: Layout {
    let minimum: CGFloat
    var count: Int?

    private static let spacing: CGFloat = 8
    private static let lineSpacing: CGFloat = 10

    func columns(in width: CGFloat?, for cells: Int) -> (count: Int, width: CGFloat) {
        // With a count of its own it keeps its width, so that ViewThatFits can turn it down. Asked how wide it
        // would like to be, or offered endless room, it is one line.
        if let count { return (max(count, 1), minimum) }
        guard let width, width.isFinite else { return (max(cells, 1), minimum) }
        let columns = max(Int(min((width + Self.spacing) / (minimum + Self.spacing), CGFloat(cells))), 1)
        return (columns, (width + Self.spacing) / CGFloat(columns) - Self.spacing)
    }

    private func lineHeights(_ subviews: Subviews, _ columns: (count: Int, width: CGFloat)) -> [CGFloat] {
        let cell = ProposedViewSize(width: columns.width, height: nil)
        return stride(from: 0, to: subviews.count, by: columns.count).map { start in
            subviews[start..<min(start + columns.count, subviews.count)].map { $0.sizeThatFits(cell).height }.max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let columns = columns(in: proposal.width, for: subviews.count)
        let heights = lineHeights(subviews, columns)
        return CGSize(
            width: CGFloat(columns.count) * (columns.width + Self.spacing) - Self.spacing,
            height: heights.reduce(0, +) + Self.lineSpacing * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = columns(in: bounds.width, for: subviews.count)
        var top = bounds.minY
        for (line, height) in lineHeights(subviews, columns).enumerated() {
            for column in 0..<columns.count where line * columns.count + column < subviews.count {
                let middle = bounds.minX + CGFloat(column) * (columns.width + Self.spacing) + columns.width / 2
                subviews[line * columns.count + column].place(
                    at: CGPoint(x: middle, y: top), anchor: .top,
                    proposal: ProposedViewSize(width: columns.width, height: nil))
            }
            top += height + Self.lineSpacing
        }
    }
}
