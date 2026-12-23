import CoreGraphics

/// Cards of one size in rows that are evenly filled.
struct GridPlan: Equatable, Sendable {
    let count: Int
    let card: CGSize
    let columns: Int
    /// The part that can be seen at once. Lower rows are scrolled to.
    let size: CGSize

    var rows: Int { Self.rows(count, columns) }
    var contentHeight: CGFloat { Self.length(rows, card.height) }

    /// Without the user's choice, up to this many cards are in one row; more are in rows that
    /// make the grid about the shape of the display. A row of five is still seen at one glance.
    static let singleRow = 5

    /// A grid for `count` cards within `available`. `maximumColumns` is the user's choice, or 0.
    init(count: Int, card: CGSize, available: CGSize, maximumColumns: Int) {
        self.count = count
        self.card = card
        let fitting = max(Self.fitting(available.width, card.width), 1)
        let most =
            maximumColumns > 0
            ? min(maximumColumns, fitting)
            : Self.suited(count: count, card: card, available: available, fitting: fitting)
        // With the rows known, each gets as many as it takes to fill them evenly.
        columns = max(Self.rows(count, Self.rows(count, most)), 1)
        let height = Self.length(Self.rows(count, columns), card.height)
        let visibleRows = max(Self.fitting(available.height, card.height), 1)
        size = CGSize(
            width: Self.length(columns, card.width), height: min(height, Self.length(visibleRows, card.height)))
    }

    /// The fewest columns with which the grid fits `available` and isn't taller for its width than
    /// that is; as many as fit when there is no such number.
    private static func suited(count: Int, card: CGSize, available: CGSize, fitting: Int) -> Int {
        guard fitting > singleRow else { return fitting }
        return (singleRow...fitting).first { columns in
            let height = length(rows(count, columns), card.height)
            let width = length(columns, card.width)
            return height <= available.height && height * available.width <= width * available.height
        } ?? fitting
    }

    private static func rows(_ count: Int, _ columns: Int) -> Int { columns > 0 ? (count + columns - 1) / columns : 0 }

    private static func length(_ items: Int, _ item: CGFloat) -> CGFloat {
        items > 0 ? CGFloat(items) * (item + PanelMetrics.gap) - PanelMetrics.gap : 0
    }

    private static func fitting(_ length: CGFloat, _ item: CGFloat) -> Int {
        Int((length + PanelMetrics.gap) / (item + PanelMetrics.gap))
    }

    /// The card at `place`, before scrolling.
    func frame(at place: Int) -> CGRect {
        CGRect(
            x: CGFloat(place % columns) * (card.width + PanelMetrics.gap),
            y: CGFloat(place / columns) * (card.height + PanelMetrics.gap), width: card.width, height: card.height)
    }

    /// How far to scroll from `offset` so that the card at `place` is in sight.
    func offset(from offset: CGFloat, toShow place: Int?) -> CGFloat {
        let range = place.map(frame).map { $0.minY...$0.maxY }
        return PanelMetrics.offset(from: offset, toShow: range, visible: size.height, content: contentHeight)
    }
}

/// Cards of any width in one row, some of them perhaps set apart at the end.
struct RowPlan: Equatable, Sendable {
    /// The cards, before scrolling.
    let frames: [CGRect]
    /// The middle of the wider gap before those set apart, if there are any and others too.
    let divider: CGFloat?
    let contentWidth: CGFloat
    /// The width that can be seen at once.
    let width: CGFloat

    /// How much wider the gap before those set apart is, with a line in its middle.
    static let apart: CGFloat = 13

    /// A row of cards with `widths`, all `height` tall, within `available`. Those from `apartFrom`
    /// on are set apart.
    init(widths: [CGFloat], height: CGFloat, available: CGFloat, apartFrom: Int? = nil) {
        var end: CGFloat = 0
        var frames: [CGRect] = []
        var divider: CGFloat?
        for (place, width) in widths.enumerated() {
            if place == apartFrom, place > 0 {
                divider = end + (Self.apart - PanelMetrics.gap) / 2
                end += Self.apart
            }
            frames.append(CGRect(x: end, y: 0, width: width, height: height))
            end += width + PanelMetrics.gap
        }
        self.frames = frames
        self.divider = divider
        contentWidth = max(end - PanelMetrics.gap, 0)
        width = min(contentWidth, available)
    }

    /// How far to scroll from `offset` so that the card at `place` is in sight.
    func offset(from offset: CGFloat, toShow place: Int?) -> CGFloat {
        let range = place.flatMap { frames.indices.contains($0) ? frames[$0].minX...frames[$0].maxX : nil }
        return PanelMetrics.offset(from: offset, toShow: range, visible: width, content: contentWidth)
    }
}
