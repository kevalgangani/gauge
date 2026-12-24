import GaugeCore
import SwiftUI
import SystemKit

/// A column of values in a ``ProcessSection``, such as CPU use or the download rate.
public struct ProcessColumn<Value>: Sendable {
    /// The heading above the column, for example "CPU".
    public let title: LocalizedStringResource
    /// Formats a row's value for this column, for example "142%".
    public let text: @Sendable (Value) -> String

    /// Creates a column.
    public init(title: LocalizedStringResource, text: @escaping @Sendable (Value) -> String) {
        self.title = title
        self.text = text
    }
}

extension ProcessSubject {
    /// The id of this app's or process's ``DisclosureRow`` in a ``ProcessSection``.
    public var disclosureID: String {
        switch id {
        case .app(let path): "process:\(path)"
        case .process(let pid, let startedAt): "process:\(pid):\(startedAt ?? 0)"
        }
    }
}

/// A list of the apps and processes using the most of something. A row opens to name the processes
/// behind it and to show, find, quit or force quit it.
///
/// Every module's list is one of these, so they all look and act the same. Its rows come from
/// ``ProcessOwners/rows(for:byApp:limit:adding:rankedBy:)``.
public struct ProcessSection<Value: Sendable>: View {
    private let title: LocalizedStringResource
    private let rows: [ProcessListRow<Value>]
    private let columns: [ProcessColumn<Value>]
    private let loadState: LoadState
    private let emptyText: LocalizedStringResource
    private let note: LocalizedStringResource?
    /// What the buttons do; tests pass actions that only record.
    var actions = ProcessActions.shared
    @Environment(\.disclosureSelection) private var selection
    @Environment(\.isSummaryDetail) private var isDetail

    /// Creates a section.
    ///
    /// - Parameters:
    ///   - title: The section's title, for example "Top processes".
    ///   - rows: The rows, highest first.
    ///   - columns: One or two columns of values.
    ///   - loadState: A spinner while loading, "—" when unavailable.
    ///   - emptyText: What an empty list says, for example "No processes to show".
    ///   - note: A sentence under the list, such as what it leaves out.
    public init(
        title: LocalizedStringResource, rows: [ProcessListRow<Value>], columns: [ProcessColumn<Value>],
        loadState: LoadState, emptyText: LocalizedStringResource, note: LocalizedStringResource? = nil
    ) {
        self.title = title
        self.rows = rows
        self.columns = columns
        self.loadState = loadState
        self.emptyText = emptyText
        self.note = note
    }

    /// The rows to draw: `rows`, and `open` after them when it has dropped out of the list, so an
    /// open row doesn't vanish while its buttons are being used.
    static func displayed(
        _ rows: [ProcessListRow<Value>], open: ProcessListRow<Value>?
    ) -> [ProcessListRow<Value>] {
        guard let open, !rows.contains(where: { $0.id == open.id }) else { return rows }
        return rows + [open]
    }

    /// The section; in an open block of the Combined dropdown only its first rows.
    public var body: some View {
        if isDetail {
            LoadStateView(loadState, minHeight: ProcessSectionMetrics.briefHeight) { briefList }
        } else {
            Tile(title: title) {
                LoadStateView(loadState, minHeight: Self.loadingHeight) { list }
                if let note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The first rows with nothing to open. A single column is the module's own value.
    @ViewBuilder private var briefList: some View {
        if rows.isEmpty {
            Text(emptyText).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: ProcessSectionMetrics.briefSpacing) {
                if columns.count > 1 { headings }
                ForEach(rows.prefix(ProcessSectionMetrics.briefCount)) { row in
                    RowLineLayout {
                        Text(verbatim: row.subject.name).lineLimit(1).truncationMode(.middle)
                        ProcessValues(value: row.value, columns: columns).rowValueStyle()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder private var list: some View {
        let shown = Self.displayed(rows, open: openRow)
        if shown.isEmpty {
            Text(emptyText).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: ProcessSectionMetrics.rowSpacing) {
                headings
                ForEach(shown) { row in
                    ProcessSectionRow(
                        row: row, columns: columns, isCurrent: rows.contains { $0.id == row.id }, actions: actions)
                }
            }
            .onChange(of: shown.map(\.id), initial: true) { _, ids in
                ProcessIconCache.shared.retain(ids)
            }
        }
    }

    /// The open row with its latest values, or as it was when it dropped out of the list.
    private var openRow: ProcessListRow<Value>? {
        guard let selection, let openID = selection.openID else { return nil }
        if let row = rows.first(where: { $0.subject.disclosureID == openID }) {
            // Not observed, so noting it while drawing redraws nothing.
            selection.openContent = row
            return row
        }
        return selection.openContent as? ProcessListRow<Value>
    }

    private var headings: some View {
        HStack(spacing: 0) {
            Text("Process", bundle: .module)
            Spacer(minLength: 8)
            ForEach(columns.indices, id: \.self) { index in
                Text(columns[index].title).processColumn(of: columns.count)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    /// The room for a spinner: the headings and three rows, so the dropdown hardly jumps.
    private static var loadingHeight: CGFloat {
        14 + 3 * (ProcessLabel.rowHeight + ProcessSectionMetrics.rowSpacing)
    }
}

@MainActor
private enum ProcessSectionMetrics {
    static let rowSpacing: CGFloat = 6
    /// The width of a column when there are several, enough for "999.9 MB/s".
    static let columnWidth: CGFloat = 76
    /// Where a name starts, after the icon, so the processes of an app line up with its name.
    static let nameInset = ProcessLabel.rowHeight + 7
    /// How many rows an open block of the Combined dropdown has.
    static let briefCount = 3
    static let briefSpacing: CGFloat = 4
    /// The room for a spinner in place of those rows.
    static let briefHeight: CGFloat = 3 * 15 + 2 * briefSpacing
}

/// A row's value in every column.
private struct ProcessValues<Value: Sendable>: View {
    let value: Value
    let columns: [ProcessColumn<Value>]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(columns.indices, id: \.self) { index in
                let column = columns[index]
                let text = column.text(value)
                Text(verbatim: text)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel(Text(verbatim: spoken(text, in: column)))
                    .processColumn(of: columns.count)
            }
        }
    }

    /// A value with its column's name when there are several to tell apart.
    private func spoken(_ text: String, in column: ProcessColumn<Value>) -> String {
        let value = ValueRow.spokenText(text)
        guard columns.count > 1 else { return value }
        return String(localized: "\(String(localized: column.title)) \(value)", bundle: .module)
    }
}

extension View {
    /// Lines a heading or a value up with the others of its column.
    fileprivate func processColumn(of count: Int) -> some View {
        frame(width: count > 1 ? ProcessSectionMetrics.columnWidth : nil, alignment: .trailing)
    }
}

/// One app or process of a ``ProcessSection``.
private struct ProcessSectionRow<Value: Sendable>: View {
    let row: ProcessListRow<Value>
    let columns: [ProcessColumn<Value>]
    /// Whether it is in the latest list; else it only stays because it is open.
    let isCurrent: Bool
    let actions: ProcessActions
    @Environment(\.disclosureSelection) private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var offered: [ProcessAction] { ProcessAction.offered(for: row.subject) }

    var body: some View {
        DisclosureRow(id: row.subject.disclosureID, canOpen: !row.breakdown.isEmpty || !offered.isEmpty) {
            ProcessLabel(subject: row.subject)
                .accessibilityActions {
                    ProcessMenuItems(subject: row.subject, dividesQuitting: false, actions: actions)
                }
        } trailing: {
            values(row.value)
        } detail: {
            VStack(alignment: .leading, spacing: 8) {
                if !row.breakdown.isEmpty { processes }
                if !offered.isEmpty { buttons }
            }
        }
        .contextMenu { ProcessMenuItems(subject: row.subject, dividesQuitting: true, actions: actions) }
    }

    /// `value` in every column. An old one is dimmed, as all old readings are.
    private func values(_ value: Value) -> some View {
        ProcessValues(value: value, columns: columns).dimmedWhenUnavailable(!isCurrent)
    }

    private var processes: some View {
        VStack(spacing: 3) {
            ForEach(row.breakdown.members) { member in
                process(Text(verbatim: member.name), member.value)
            }
            if let value = row.breakdown.otherValue {
                process(Text("\(row.breakdown.otherCount) others", bundle: .module), value)
            }
        }
        .padding(.leading, ProcessSectionMetrics.nameInset)
    }

    private func process(_ name: Text, _ value: Value) -> some View {
        RowLineLayout {
            name.foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            values(value).rowValueStyle()
        }
        .accessibilityElement(children: .combine)
    }

    private var buttons: some View {
        SpreadLayout(spacing: 6) {
            ForEach(offered, id: \.self) { action in
                Button {
                    guard actions.perform(action, on: row.subject) else { return }
                    withAnimation(DisclosureMotion.animation(reduceMotion: reduceMotion)) { selection?.close() }
                } label: {
                    Text(action.buttonTitle).lineLimit(1).frame(maxWidth: .infinity)
                }
            }
        }
        .controlSize(.small)
    }
}

/// Places views on one line over the whole width, each as wide as it asks plus an equal share of
/// what is left.
private struct SpreadLayout: Layout {
    let spacing: CGFloat

    private func widths(_ subviews: Subviews, in width: CGFloat) -> [CGFloat] {
        let asked = subviews.map { $0.sizeThatFits(.unspecified).width }
        let left = width - asked.reduce(0, +) - spacing * CGFloat(subviews.count - 1)
        return asked.map { $0 + left / CGFloat(subviews.count) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let asked = sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0))
        return CGSize(width: proposal.width ?? asked, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var start = bounds.minX
        for (subview, width) in zip(subviews, widths(subviews, in: bounds.width)) {
            subview.place(
                at: CGPoint(x: start, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            start += width + spacing
        }
    }
}
