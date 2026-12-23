import CoreGraphics

/// Where everything in the panel is, with the origin at its top left.
///
/// Both drawing and the pointer go by it, so what lights up under the pointer is always what a
/// click chooses.
struct PanelPlan: Equatable, Sendable {
    struct Card<ID: Hashable & Sendable>: Equatable, Sendable {
        let id: ID
        let frame: CGRect
    }

    /// The size of the window that holds it all.
    var size = CGSize.zero
    /// The parts with a background: one for the grid, two for the row of icons.
    var pieces: [CGRect] = []
    /// The line with the typed text, or with the shortcuts.
    var line: CGRect?
    /// Where it says that nothing matches.
    var message: CGRect?
    /// The marked app's name and its window's title, above the row of icons.
    var header: CGRect?
    /// The cards of windows, and the part of the panel they are seen in.
    var cards: [Card<EntryID>] = []
    var cardArea = CGRect.zero
    /// The icons of apps, likewise.
    var icons: [Card<pid_t>] = []
    var iconArea = CGRect.zero
    /// The line between the apps with windows and those without.
    var divider: CGFloat?
    /// How far cards and icons are scrolled.
    var cardOffset: CGFloat = 0
    var iconOffset: CGFloat = 0
    /// The grid's columns, which up and down go by; nil in a row.
    var columns: Int?

    // MARK: - Under the pointer

    enum Hit: Equatable {
        case entry(EntryID)
        case app(pid_t)
        case closeButton(EntryID)
        /// A part of the panel where nothing is.
        case nothing
        case outside
    }

    /// The close button of a card, at its picture's corner, and how far around it a click counts:
    /// 24 points across are easily hit.
    static func closeButton(of card: CGRect) -> CGRect {
        CGRect(x: card.minX + 2, y: card.minY + 2, width: 24, height: 24)
    }

    /// What is at `point`. Only the card in `withCloseButton` has such a button.
    func hit(at point: CGPoint, withCloseButton: EntryID? = nil) -> Hit {
        if cardArea.contains(point), let card = cards.first(where: { $0.frame.contains(point) }) {
            let isOnButton = card.id == withCloseButton && Self.closeButton(of: card.frame).contains(point)
            return isOnButton ? .closeButton(card.id) : .entry(card.id)
        }
        if iconArea.contains(point), let icon = icons.first(where: { $0.frame.contains(point) }) {
            return .app(icon.id)
        }
        return pieces.contains { $0.contains(point) } ? .nothing : .outside
    }
}

/// What the plan depends on besides the entries.
struct PanelLook: Equatable, Sendable {
    var layout = SwitcherLayout.previews
    var metrics = PanelMetrics(size: .normal)
    /// Whether the grid's cards are only pictures.
    var isMinimal = false
    var maximumColumns = 0
    var showsHints = true
    /// The room there is on the display.
    var available = CGSize(width: 1400, height: 850)
}

extension PanelPlan {
    // MARK: - The grid

    /// The plan of the grid for `entries`, scrolled as little as possible from where `earlier` was.
    static func grid(
        _ entries: [SwitcherEntry], marked: Int?, isFiltering: Bool, look: PanelLook, earlier: PanelPlan
    ) -> PanelPlan {
        let padding = PanelMetrics.padding
        let line = isFiltering ? PanelMetrics.line + PanelMetrics.gap : 0
        let room = CGSize(
            width: look.available.width - 2 * padding, height: look.available.height - 2 * padding - line)
        let card = look.metrics.gridCard(isMinimal: look.isMinimal)
        let grid = GridPlan(count: entries.count, card: card, available: room, maximumColumns: look.maximumColumns)
        let content = CGSize(
            width: max(grid.size.width, isFiltering || entries.isEmpty ? PanelMetrics.narrowest : 0),
            height: entries.isEmpty ? PanelMetrics.header : grid.size.height)
        var plan = PanelPlan()
        plan.size = CGSize(width: content.width + 2 * padding, height: content.height + 2 * padding + line)
        plan.pieces = [CGRect(origin: .zero, size: plan.size)]
        plan.columns = grid.columns
        if isFiltering {
            plan.line = CGRect(x: padding, y: padding, width: content.width, height: PanelMetrics.line)
        }
        let area = CGRect(
            x: ((plan.size.width - grid.size.width) / 2).rounded(), y: padding + line, width: grid.size.width,
            height: grid.size.height)
        if entries.isEmpty {
            plan.message = CGRect(x: padding, y: padding + line, width: content.width, height: content.height)
            return plan
        }
        plan.cardOffset = grid.offset(from: earlier.cardOffset, toShow: marked)
        plan.cardArea = area
        plan.cards = entries.enumerated().map { place, entry in
            Card(id: entry.id, frame: grid.frame(at: place).offsetBy(dx: area.minX, dy: area.minY - plan.cardOffset))
        }
        return plan
    }

    // MARK: - The row of icons

    /// What is known of one app for the part above the icons.
    struct Shown: Equatable, Sendable {
        /// The cards of the marked app's windows.
        var cards: [EntryID] = []
        var widths: [CGFloat] = []
        /// The marked one's place among them.
        var marked: Int?
        /// The width its name and count need.
        var header: CGFloat = 0
    }

    /// What there is in the row of icons and above it.
    struct Strip: Equatable, Sendable {
        var groups: [AppGroup]
        /// The marked app's place among them, and what is shown of it.
        var marked: Int?
        var shown = Shown()
        /// The width the part above the icons would need for any of the apps, so the window keeps
        /// its size while the mark moves.
        var widest: CGFloat = 0
    }

    /// The plan of the row of icons.
    static func strip(_ strip: Strip, isFiltering: Bool, look: PanelLook, earlier: PanelPlan) -> PanelPlan {
        let groups = strip.groups
        let padding = PanelMetrics.padding
        let card = look.metrics.iconCard
        let room = look.available.width - 2 * padding
        let icons = RowPlan(
            widths: groups.map { _ in card.width }, height: card.height, available: room,
            apartFrom: groups.firstIndex { !$0.hasWindow })
        let line = look.showsHints || isFiltering ? PanelMetrics.line + PanelMetrics.gap : 0
        let lower = CGSize(
            width: max(icons.width, line > 0 ? PanelMetrics.narrowest : 0) + 2 * padding,
            height: card.height + line + 2 * padding)
        let cardHeight = look.metrics.stripCardHeight(showsPictures: look.layout.showsPictures)
        let upperHeight = PanelMetrics.header + PanelMetrics.gap + cardHeight + 2 * padding

        var plan = PanelPlan()
        plan.size = CGSize(
            width: max(lower.width, min(strip.widest, room) + 2 * padding),
            height: upperHeight + PanelMetrics.gap + lower.height)
        let lowerPiece = CGRect(
            x: ((plan.size.width - lower.width) / 2).rounded(), y: upperHeight + PanelMetrics.gap, width: lower.width,
            height: lower.height)
        plan.pieces = [lowerPiece]
        plan.iconArea = CGRect(
            x: (lowerPiece.midX - icons.width / 2).rounded(), y: lowerPiece.minY + padding, width: icons.width,
            height: card.height)
        if line > 0 {
            plan.line = CGRect(
                x: lowerPiece.minX + padding, y: lowerPiece.maxY - padding - PanelMetrics.line,
                width: lower.width - 2 * padding, height: PanelMetrics.line)
        }
        guard !groups.isEmpty else {
            plan.message = CGRect(
                x: lowerPiece.minX + padding, y: lowerPiece.minY + padding, width: lower.width - 2 * padding,
                height: card.height)
            return plan
        }
        plan.iconOffset = icons.offset(from: earlier.iconOffset, toShow: strip.marked)
        let shift = plan.iconArea.minX - plan.iconOffset
        plan.divider = icons.divider.map { $0 + shift }
        plan.icons = zip(groups, icons.frames).map { group, frame in
            Card(id: group.id, frame: frame.offsetBy(dx: shift, dy: plan.iconArea.minY))
        }
        plan.addUpperPiece(strip.shown, room: room, height: upperHeight, cardHeight: cardHeight, earlier: earlier)
        return plan
    }

    /// Adds the part above the icons, exactly as large as what is in it and right above them.
    private mutating func addUpperPiece(
        _ shown: Shown, room: CGFloat, height: CGFloat, cardHeight: CGFloat, earlier: PanelPlan
    ) {
        let padding = PanelMetrics.padding
        let row = RowPlan(widths: shown.widths, height: cardHeight, available: room)
        let width = min(max(row.width, shown.header), room)
        // An app with no window has only its name there.
        let unused = shown.cards.isEmpty ? cardHeight + PanelMetrics.gap : 0
        let piece = CGRect(
            x: ((size.width - width) / 2 - padding).rounded(), y: unused, width: width + 2 * padding,
            height: height - unused)
        pieces.insert(piece, at: 0)
        header = CGRect(
            x: piece.minX + padding, y: piece.minY + padding, width: width, height: PanelMetrics.header)
        guard !shown.cards.isEmpty else { return }
        cardArea = CGRect(
            x: (piece.midX - row.width / 2).rounded(), y: padding + PanelMetrics.header + PanelMetrics.gap,
            width: row.width, height: cardHeight)
        // Another app's row starts at its beginning, not where the last one was scrolled to.
        let isSameRow = earlier.cards.map(\.id) == shown.cards
        cardOffset = row.offset(from: isSameRow ? earlier.cardOffset : 0, toShow: shown.marked)
        cards = zip(shown.cards, row.frames).map { id, frame in
            Card(id: id, frame: frame.offsetBy(dx: cardArea.minX - cardOffset, dy: cardArea.minY))
        }
    }
}
