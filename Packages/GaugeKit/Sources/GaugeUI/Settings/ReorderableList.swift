import GaugeCore
import SwiftUI

/// A list in a settings form whose rows are dragged to reorder them: each has a drag handle, its
/// content and, where it can be removed, a trash button. VoiceOver gets Move Up, Move Down and
/// Remove instead. With Keyboard Navigation on, Tab stops at the handles, and the arrow keys move the
/// row of the one that has the keyboard.
///
/// The rows can stand in columns, read line by line. There are fewer where the longest name needs more room,
/// as in a narrow window or in another language.
///
/// With ``onSelect(selected:perform:)`` one row is selected, as in a table: a click, the arrow keys
/// and VoiceOver choose it, and Delete removes it.
///
/// It fills one row of a grouped `Form`, so don't use it elsewhere.
public struct ReorderableList<Row: View>: View {
    private let ids: [String]
    private let columns: Int
    private let rowHeight: CGFloat
    private let onMove: (_ id: String, _ index: Int) -> Void
    private let canMove: (_ id: String) -> Bool
    private let onRemove: ((_ id: String) -> Void)?
    private let canRemove: (_ id: String) -> Bool
    private let name: (_ id: String) -> Text
    private let row: (_ id: String) -> Row
    private var selectedID: String?
    private var select: ((_ id: String) -> Void)?
    @FocusState private var isFocused: Bool
    @Environment(\.layoutDirection) private var layoutDirection

    /// Creates the list.
    ///
    /// - Parameters:
    ///   - ids: The rows' ids, in order.
    ///   - columns: How many rows stand side by side at most.
    ///   - rowHeight: Every row's height.
    ///   - onMove: Moves the row with an id to an index.
    ///   - canMove: Whether the row with an id has a place of its own. Those that haven't come last, and
    ///     have no handle.
    ///   - onRemove: Removes the row with an id; nil for a list whose rows stay.
    ///   - canRemove: Whether the row with an id can be removed.
    ///   - name: What VoiceOver calls the row with an id.
    ///   - row: The content between the handle and the trash button.
    public init(
        ids: [String], columns: Int = 1, rowHeight: CGFloat = 40,
        onMove: @escaping (_ id: String, _ index: Int) -> Void,
        canMove: @escaping (_ id: String) -> Bool = { _ in true }, onRemove: ((_ id: String) -> Void)? = nil,
        canRemove: @escaping (_ id: String) -> Bool = { _ in true },
        name: @escaping (_ id: String) -> Text, @ViewBuilder row: @escaping (_ id: String) -> Row
    ) {
        self.ids = ids
        self.columns = columns
        self.rowHeight = rowHeight
        self.onMove = onMove
        self.canMove = canMove
        self.onRemove = onRemove
        self.canRemove = canRemove
        self.name = name
        self.row = row
    }

    /// Shows the row `selected` as the selected one and calls `action` with the id of the row the
    /// user selects.
    public func onSelect(selected: String?, perform action: @escaping (_ id: String) -> Void) -> Self {
        var copy = self
        copy.selectedID = selected
        copy.select = action
        return copy
    }

    /// The list.
    public var body: some View {
        if let select {
            rows
                // Like a table: a click takes the keyboard, so the arrow keys and Delete go here.
                .focusable(interactions: .edit)
                .focused($isFocused)
                // The selected row says it, as in a table.
                .focusEffectDisabled()
                .onMoveCommand { direction in
                    if let id = neighbour(towards: direction) { select(id) }
                }
                .onDeleteCommand { selectedID.flatMap(removal)?() }
        } else {
            rows
        }
    }

    @ViewBuilder private var rows: some View {
        if columns == 1 {
            rows(columns: 1).formListRows()
        } else {
            // As many as the names leave room for.
            ViewThatFits(in: .horizontal) {
                ForEach((1...columns).reversed(), id: \.self) { rows(columns: $0) }
            }
        }
    }

    private func rows(columns: Int) -> some View {
        DraggableRows(
            ids: ids, columns: columns, rowHeight: rowHeight, hasLines: self.columns == 1, canMove: canMove
        ) { id in
            selectable(
                id, listRow(id, columns: columns).accessibilityElement(children: .contain).accessibilityLabel(name(id))
            )
            .accessibilityActions { actions(for: id) }
        }
        .onMoveRow(perform: onMove)
    }

    /// `row` with what selects it, in a list that has a selection.
    @ViewBuilder private func selectable(_ id: String, _ row: some View) -> some View {
        if let select {
            row
                .onTapGesture {
                    isFocused = true
                    select(id)
                }
                .accessibilityAddTraits(id == selectedID ? .isSelected : [])
                .accessibilityAction { select(id) }
        } else {
            row
        }
    }

    private func listRow(_ id: String, columns: Int) -> some View {
        let isSelected = id == selectedID
        return HStack(spacing: 8) {
            DragHandle()
                .opacity(canMove(id) ? 1 : 0)
                .focusable(canMove(id), interactions: .activate)
                .onMoveCommand { direction in
                    if let offset = offset(towards: direction, columns: columns) { move(of: id, by: offset)?() }
                }
            row(id)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let remove = removal(of: id) {
                RemoveButton(name(id), action: remove)
            }
        }
        .frame(maxHeight: .infinity)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.accentColor.opacity(isFocused ? 0.28 : 0.16))
                    .padding(.horizontal, -Self.selectionInset)
                    .padding(.vertical, 3)
            }
        }
        .contentShape(.rect)
    }

    /// How far the selection reaches past a row's content on each side.
    private static var selectionInset: CGFloat { 6 }

    /// How many places on an arrow key moves a row: to the line above or below, or among columns to the one
    /// beside it.
    private func offset(towards direction: MoveCommandDirection, columns: Int) -> Int? {
        let isMirrored = layoutDirection == .rightToLeft
        switch direction {
        case .up: return -columns
        case .down: return columns
        case .left where columns > 1: return isMirrored ? 1 : -1
        case .right where columns > 1: return isMirrored ? -1 : 1
        default: return nil
        }
    }

    /// The row above or below the selected one.
    private func neighbour(towards direction: MoveCommandDirection) -> String? {
        guard let index = ids.firstIndex(where: { $0 == selectedID }) else { return ids.first }
        let next =
            switch direction {
            case .up: index - 1
            case .down: index + 1
            default: index
            }
        return ids.indices.contains(next) ? ids[next] : nil
    }

    /// What moves the row with `id` by `offset` places, or nil when it can't go there.
    private func move(of id: String, by offset: Int) -> (() -> Void)? {
        guard canMove(id), let index = ids.firstIndex(of: id), ids.indices.contains(index + offset),
            canMove(ids[index + offset])
        else { return nil }
        return { onMove(id, index + offset) }
    }

    /// What removes the row with `id`, or nil when it stays.
    private func removal(of id: String) -> (() -> Void)? {
        guard let onRemove, canRemove(id) else { return nil }
        return { onRemove(id) }
    }

    @ViewBuilder private func actions(for id: String) -> some View {
        if let moveUp = move(of: id, by: -1) {
            Button(action: moveUp) { Text("Move Up", bundle: .module) }
        }
        if let moveDown = move(of: id, by: 1) {
            Button(action: moveDown) { Text("Move Down", bundle: .module) }
        }
        if let remove = removal(of: id) {
            Button(action: remove) { Text("Remove", bundle: .module) }
        }
    }
}
