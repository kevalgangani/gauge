import AppKit
import Observation

/// What the panel shows: the open session, where each thing is, and what the pointer is over.
@MainActor
@Observable
final class PanelModel {
    private(set) var session: SwitcherSession
    private(set) var plan = PanelPlan()
    /// The apps in the row of icons.
    private(set) var groups: [AppGroup] = []
    /// The card under the pointer, which has a close button in the grid.
    var hovered: EntryID?
    let look: PanelLook
    let pictures: WindowPictures
    /// The keys that are named in the line below the icons.
    let hints: [Hint]
    /// Whether the mark glides from one entry to the next.
    let glides: Bool
    /// Whether nothing may show through the background.
    let isSolid: Bool

    /// One of the shortcuts below the icons.
    struct Hint: Equatable {
        let keys: String
        let action: LocalizedStringResource
    }

    init(
        session: SwitcherSession, look: PanelLook, pictures: WindowPictures, hints: [Hint] = [], glides: Bool = true,
        isSolid: Bool = false
    ) {
        self.session = session
        self.look = look
        self.pictures = pictures
        self.hints = hints
        self.glides = glides
        self.isSolid = isSolid
        makePlan()
    }

    /// Shows `session` as it is now.
    func show(_ session: SwitcherSession) {
        guard session != self.session else { return }
        self.session = session
        makePlan()
        if let hovered, session.entry(hovered) == nil { self.hovered = nil }
    }

    /// The card with a close button: the one under the pointer, in the grid, if it is a window's.
    var closeable: EntryID? {
        guard look.layout == .previews, let hovered, session.entry(hovered)?.window != nil else { return nil }
        return hovered
    }

    /// The app of the marked entry.
    var markedGroup: AppGroup? {
        session.markedEntry.flatMap { entry in groups.first { $0.id == entry.app.pid } }
    }

    /// The entry an app's icon stands for: the marked one if it is the app's, else its most
    /// recently used one.
    func entry(for app: pid_t) -> SwitcherEntry? {
        if let marked = session.markedEntry, marked.app.pid == app { return marked }
        return groups.first { $0.id == app }?.entries.first
    }

    /// The windows whose pictures are shown, in the order they are needed.
    var pictureOrder: [CGWindowID] {
        guard look.layout.showsPictures else { return [] }
        let first = look.layout == .icons ? markedGroup?.entries ?? [] : []
        var seen: Set<CGWindowID> = []
        return (first + session.matches + session.entries).compactMap(\.window?.id).filter { seen.insert($0).inserted }
    }

    // MARK: - The plan

    private func makePlan() {
        let entries = session.matches
        if look.layout == .previews {
            plan = .grid(
                entries, marked: session.markedPlace, isFiltering: session.isFiltering, look: look, earlier: plan)
            return
        }
        groups = AppGroup.groups(of: entries)
        let marked = markedGroup
        let strip = PanelPlan.Strip(
            groups: groups, marked: groups.firstIndex { $0.id == marked?.id }, shown: marked.map(shown) ?? .init(),
            widest: groups.map { width(of: shown($0)) }.max() ?? 0)
        plan = .strip(strip, isFiltering: session.isFiltering, look: look, earlier: plan)
    }

    /// What there is to show of an app above the icons.
    private func shown(_ group: AppGroup) -> PanelPlan.Shown {
        let windows = group.windows
        let widths = windows.map { entry in
            look.layout.showsPictures
                ? look.metrics.stripCard(for: entry.window?.frame).width : PanelText.titleCardWidth(entry)
        }
        return PanelPlan.Shown(
            cards: windows.map(\.id), widths: widths, marked: windows.firstIndex { $0.id == session.mark },
            header: PanelText.headerWidth(group))
    }

    private func width(of shown: PanelPlan.Shown) -> CGFloat {
        max(shown.widths.reduce(0) { $0 + $1 + PanelMetrics.gap } - PanelMetrics.gap, shown.header)
    }
}

/// The fonts of the panel, and how wide texts are in them.
@MainActor
enum PanelText {
    static let name = NSFont.systemFont(ofSize: 15, weight: .semibold)
    static let title = NSFont.systemFont(ofSize: 12, weight: .medium)
    static let detail = NSFont.systemFont(ofSize: 11)

    /// The room each mark beside a title takes.
    static let mark: CGFloat = 16

    static func width(_ text: String, _ font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }

    /// The width of a card that has only the title and the marks of a window.
    static func titleCardWidth(_ entry: SwitcherEntry) -> CGFloat {
        let marks = CGFloat(EntryState.marks(of: entry).count) * mark
        let wanted = width(entry.title, title) + marks + 2 * PanelMetrics.inset + 4
        return min(max(wanted, PanelMetrics.titleWidths.lowerBound), PanelMetrics.titleWidths.upperBound)
    }

    /// The width an app's name and its number of windows need, whatever its windows are called.
    static func headerWidth(_ group: AppGroup) -> CGFloat {
        let count = String(localized: EntryState.count(of: group))
        // A title shorter than this would hardly say anything.
        return max(width(group.app.name, name) + PanelMetrics.gap + width(count, detail) + 4, 180)
    }
}
