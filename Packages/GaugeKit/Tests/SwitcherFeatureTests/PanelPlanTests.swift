import CoreGraphics
import Testing

@testable import SwitcherFeature

/// How cards fill rows, what is in sight, and what is under the pointer.
struct PanelPlanTests {
    private let card = CGSize(width: 240, height: 200)

    /// The numbers of cards in each row of a grid for `count` in `width` by `height`.
    private func rows(_ count: Int, _ width: CGFloat, _ height: CGFloat, columns: Int = 0) -> [Int] {
        let grid = GridPlan(
            count: count, card: card, available: CGSize(width: width, height: height), maximumColumns: columns)
        return (0..<grid.rows).map { row in (0..<count).filter { $0 / grid.columns == row }.count }
    }

    @Test func rowsAreEvenlyFilled() {
        #expect(rows(11, 1100, 900) == [4, 4, 3])
        #expect(rows(5, 1100, 900) == [3, 2])
        #expect(rows(8, 1600, 900) == [4, 4])
        #expect(rows(4, 1600, 900) == [4])
        #expect(rows(1, 1600, 900) == [1])
        #expect(rows(0, 1600, 900) == [])
    }

    @Test func theUsersColumnsAreAMaximum() {
        #expect(rows(7, 3000, 1000, columns: 2) == [2, 2, 2, 1])
        #expect(rows(7, 3000, 1000, columns: 10) == [7])
        #expect(rows(12, 3000, 1000, columns: 10) == [6, 6])
        // No more than fit, whatever was asked for.
        #expect(rows(7, 1100, 1000, columns: 10) == [4, 3])
        #expect(rows(3, 100, 100, columns: 10) == [1, 1, 1])
    }

    @Test func manyCardsMakeAGridOfTheDisplaysShape() {
        let grid = GridPlan(
            count: 30, card: card, available: CGSize(width: 3700, height: 2000), maximumColumns: 0)
        #expect(grid.size.height <= 2000 && grid.contentHeight == grid.size.height)
        #expect(grid.size.width / grid.size.height > 1.6 && grid.size.width < 2600)
    }

    @Test func theMarkedCardStaysInSight() {
        let grid = GridPlan(count: 40, card: card, available: CGSize(width: 1100, height: 500), maximumColumns: 0)
        #expect(grid.columns == 4 && grid.size.height < 500 && grid.contentHeight > 2000)
        var offset: CGFloat = 0
        for place in Array(0..<40) + (0..<40).reversed() {
            offset = grid.offset(from: offset, toShow: place)
            let frame = grid.frame(at: place).offsetBy(dx: 0, dy: -offset)
            #expect(frame.minY >= 0 && frame.maxY <= grid.size.height)
        }
        #expect(offset == 0)
        // It moves no more than it has to.
        #expect(grid.offset(from: 300, toShow: 8) == 300)
    }

    /// As with Extra Large on a display of 1280 by 720 points.
    @Test(arguments: [0, 4, 13, 30] as [CGFloat])
    func aCardIsWholeEvenWithoutRoomBesideIt(spare: CGFloat) {
        let height = card.height + spare
        let grid = GridPlan(count: 40, card: card, available: CGSize(width: 1100, height: height), maximumColumns: 0)
        #expect(grid.rows > 1 && grid.size.height < 2 * card.height)
        var offset: CGFloat = 0
        for place in Array(0..<40) + (0..<40).reversed() {
            offset = grid.offset(from: offset, toShow: place)
            let frame = grid.frame(at: place).offsetBy(dx: 0, dy: -offset)
            #expect(frame.minY >= 0 && frame.maxY <= grid.size.height)
        }
        #expect(offset == 0)
    }

    @Test func aLongRowScrollsToo() {
        let row = RowPlan(widths: Array(repeating: 100, count: 20), height: 50, available: 500, apartFrom: 18)
        #expect(row.width == 500 && row.contentWidth > 2000)
        let offset = row.offset(from: 0, toShow: 19)
        #expect(offset == row.contentWidth - 500)
        #expect(row.offset(from: offset, toShow: 0) == 0)
        let gaps = zip(row.frames, row.frames.dropFirst()).map { $1.minX - $0.maxX }
        #expect(gaps[16] == PanelMetrics.gap && gaps[17] == PanelMetrics.gap + RowPlan.apart)
        #expect(row.divider.map { $0 > row.frames[17].maxX && $0 < row.frames[18].minX } == true)
        #expect(RowPlan(widths: [100], height: 50, available: 500, apartFrom: 0).divider == nil)
    }

    // MARK: - The whole panel

    private func entries(_ count: Int) -> [SwitcherEntry] {
        (1...max(count, 1)).prefix(count).map { SwitcherSessionTests.entry(CGWindowID($0)) }
    }

    private func grid(_ count: Int, marked: Int? = 0, isFiltering: Bool = false, _ look: PanelLook = PanelLook())
        -> PanelPlan
    {
        .grid(entries(count), marked: marked, isFiltering: isFiltering, look: look, earlier: PanelPlan())
    }

    @Test func thePanelFitsItsContentAndTheDisplay() {
        let look = PanelLook(available: CGSize(width: 1300, height: 700))
        for count in [1, 3, 9, 100] {
            for isFiltering in [false, true] {
                let plan = grid(count, isFiltering: isFiltering, look)
                #expect(plan.size.width <= 1300 && plan.size.height <= 700)
                #expect(plan.pieces == [CGRect(origin: .zero, size: plan.size)])
                #expect(plan.pieces[0].contains(plan.cardArea) && (plan.line != nil) == isFiltering)
            }
        }
        #expect(grid(2).size.width < grid(3).size.width)
    }

    @Test func whatIsUnderThePointerIsWhatIsDrawnThere() throws {
        let plan = grid(6, marked: 0)
        let card = try #require(plan.cards.dropFirst(4).first)
        let middle = CGPoint(x: card.frame.midX, y: card.frame.midY)
        #expect(plan.hit(at: middle) == .entry(.window(5)))
        #expect(plan.hit(at: CGPoint(x: 2, y: 2)) == .nothing)
        #expect(plan.hit(at: CGPoint(x: -2, y: 2)) == .outside)
        #expect(plan.hit(at: CGPoint(x: card.frame.minX - 4, y: middle.y)) == .nothing)
        let corner = CGPoint(x: card.frame.minX + 8, y: card.frame.minY + 8)
        #expect(plan.hit(at: corner) == .entry(.window(5)))
        #expect(plan.hit(at: corner, withCloseButton: .window(5)) == .closeButton(.window(5)))
        #expect(plan.hit(at: corner, withCloseButton: .window(1)) == .entry(.window(5)))
    }

    @Test func whatIsScrolledAwayIsNotUnderThePointer() throws {
        let look = PanelLook(available: CGSize(width: 1300, height: 700))
        let plan = grid(100, marked: 99, look)
        #expect(plan.cardOffset > 0)
        let first = try #require(plan.cards.first)
        #expect(plan.hit(at: CGPoint(x: first.frame.midX, y: first.frame.midY)) == .outside)
        #expect(plan.hit(at: CGPoint(x: plan.size.width / 2, y: 6)) == .nothing)
        let shown = PanelPlan.grid(entries(100), marked: 97, isFiltering: false, look: look, earlier: plan)
        #expect(shown.cardOffset == plan.cardOffset)
    }

    private func strip(_ shown: PanelPlan.Shown, apps: Int = 3, widest: CGFloat = 900) -> PanelPlan {
        let groups = AppGroup.groups(
            of: (1...max(apps, 1)).prefix(apps).map { SwitcherSessionTests.entry(CGWindowID($0), app: pid_t($0)) })
        return .strip(
            .init(groups: groups, marked: 0, shown: shown, widest: widest), isFiltering: false,
            look: PanelLook(layout: .icons), earlier: PanelPlan())
    }

    @Test func thePartAboveTheIconsIsAsWideAsItsWindows() throws {
        let metrics = PanelMetrics(size: .normal)
        func piece(_ frame: CGRect, header: CGFloat = 180) throws -> CGRect {
            let width = metrics.stripCard(for: frame).width
            let plan = strip(.init(cards: [.window(1)], widths: [width], marked: 0, header: header))
            let card = try #require(plan.cards.first).frame
            #expect(plan.pieces[0].contains(card) && abs(card.midX - plan.pieces[0].midX) <= 1)
            return plan.pieces[0]
        }
        let narrow = try piece(CGRect(x: 0, y: 0, width: 300, height: 900))
        let wide = try piece(CGRect(x: 0, y: 0, width: 1800, height: 900))
        #expect(narrow.width < 220 && wide.width > narrow.width + 80)
        #expect(wide.width == metrics.stripCard(for: CGRect(x: 0, y: 0, width: 2, height: 1)).width + 32)
        // The app's name still fits above a narrow window.
        #expect(try piece(CGRect(x: 0, y: 0, width: 300, height: 900), header: 260).width == 292)
    }

    @Test func theIconsStayWhereTheyAreWhileTheMarkMoves() {
        let first = strip(.init(cards: [.window(1)], widths: [120], marked: 0, header: 180))
        let second = strip(.init(cards: [.window(2), .window(3)], widths: [400, 400], marked: 1, header: 180))
        #expect(first.size == second.size && first.icons == second.icons && first.pieces[1] == second.pieces[1])
        #expect(second.hit(at: CGPoint(x: second.icons[1].frame.midX, y: second.icons[1].frame.midY)) == .app(2))
        #expect(first.hit(at: CGPoint(x: 1, y: 1)) == .outside)
    }

    @Test func anAppWithNoWindowHasOnlyItsNameAboveTheIcons() {
        let plan = strip(.init(header: 200))
        let other = strip(.init(cards: [.window(1)], widths: [120], marked: 0, header: 200))
        #expect(plan.pieces[0].height < 80 && plan.pieces[0].maxY == other.pieces[0].maxY)
        #expect(plan.icons == other.icons && plan.header.map(plan.pieces[0].contains) == true)
    }

    @Test func withNoMatchThePanelSaysSo() {
        let plan = strip(.init(), apps: 0, widest: 0)
        #expect(plan.message != nil && plan.pieces.count == 1 && plan.cards.isEmpty && plan.icons.isEmpty)
        let grid = grid(0, marked: nil, isFiltering: true)
        #expect(grid.message != nil && grid.line != nil && grid.cards.isEmpty)
    }
}

/// What VoiceOver says.
struct EntryStateTests {
    @Test func anEntrySaysWhatItIs() {
        #expect(EntryState.spoken(SwitcherSessionTests.entry(1, "Letter", name: "Pages")) == "Letter, Pages")
        #expect(EntryState.spoken(SwitcherSessionTests.entry(1, "Inbox — Mail", name: "Mail")) == "Inbox — Mail")
        #expect(
            EntryState.spoken(SwitcherSessionTests.entry(1, "Google Search", name: "Arc")) == "Google Search, Arc")
        let hidden = RunningApp(pid: 1, bundleID: nil, name: "Notes", isHidden: true)
        var window = ListedWindow(id: 1, app: hidden, process: 1, title: "Notes")
        window.isMinimized = true
        window.isElsewhere = true
        let entry = SwitcherEntry(window: window)
        #expect(EntryState.spoken(entry) == "Notes, minimized, hidden, on another Space")
        #expect(EntryState.spoken(SwitcherEntry(app: hidden, hasNoWindow: true)) == "Notes, no window, hidden")
    }

    @Test func anAppInTheRowOfIconsSaysItsMarkedWindow() {
        let entries = [
            SwitcherSessionTests.entry(1, "Letter", name: "Pages"),
            SwitcherSessionTests.entry(2, "Report", name: "Pages"),
        ]
        let group = AppGroup.groups(of: entries)[0]
        #expect(EntryState.spoken(group, standingFor: entries[1]) == "Report, Pages, 2 windows")
    }
}

/// How many windows an app has, under its icon.
struct WindowCountTests {
    @Test func theNumberOfWindowsIsSaidInItsPluralForm() {
        for (windows, words) in [(1, "1 window"), (2, "2 windows"), (5, "5 windows")] {
            let entries = (1...windows).map { SwitcherSessionTests.entry(UInt32($0), "Page \($0)", name: "Pages") }
            #expect(String(localized: EntryState.count(of: AppGroup.groups(of: entries)[0])) == words)
        }
    }
}
