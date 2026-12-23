import GaugeCore
import SwiftUI

/// A list in a settings form whose rows are dragged to reorder them: each has a drag handle, its
/// content and, where it can be removed, a trash button. VoiceOver gets Move Up, Move Down and
/// Remove instead.
///
/// It fills one row of a grouped `Form`, so don't use it elsewhere.
public struct ReorderableList<Row: View>: View {
    private let ids: [String]
    private let rowHeight: CGFloat
    private let onMove: (_ id: String, _ index: Int) -> Void
    private let onRemove: ((_ id: String) -> Void)?
    private let canRemove: (_ id: String) -> Bool
    private let name: (_ id: String) -> Text
    private let row: (_ id: String) -> Row

    /// Creates the list.
    ///
    /// - Parameters:
    ///   - ids: The rows' ids, in order.
    ///   - rowHeight: Every row's height.
    ///   - onMove: Moves the row with an id to an index.
    ///   - onRemove: Removes the row with an id; nil for a list whose rows stay.
    ///   - canRemove: Whether the row with an id can be removed.
    ///   - name: What VoiceOver calls the row with an id.
    ///   - row: The content between the handle and the trash button.
    public init(
        ids: [String], rowHeight: CGFloat = 40, onMove: @escaping (_ id: String, _ index: Int) -> Void,
        onRemove: ((_ id: String) -> Void)? = nil, canRemove: @escaping (_ id: String) -> Bool = { _ in true },
        name: @escaping (_ id: String) -> Text, @ViewBuilder row: @escaping (_ id: String) -> Row
    ) {
        self.ids = ids
        self.rowHeight = rowHeight
        self.onMove = onMove
        self.onRemove = onRemove
        self.canRemove = canRemove
        self.name = name
        self.row = row
    }

    /// The list.
    public var body: some View {
        DraggableRows(ids: ids, rowHeight: rowHeight) { id in
            HStack(spacing: 8) {
                DragHandle()
                row(id)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let remove = removal(of: id) {
                    RemoveButton(name(id), action: remove)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(name(id))
            .accessibilityActions { actions(for: id) }
        }
        .onMoveRow(perform: onMove)
        .formListRows()
    }

    /// What removes the row with `id`, or nil when it stays.
    private func removal(of id: String) -> (() -> Void)? {
        guard let onRemove, canRemove(id) else { return nil }
        return { onRemove(id) }
    }

    @ViewBuilder private func actions(for id: String) -> some View {
        if let index = ids.firstIndex(of: id) {
            if index > 0 {
                Button {
                    onMove(id, index - 1)
                } label: {
                    Text("Move Up", bundle: .module)
                }
            }
            if index < ids.count - 1 {
                Button {
                    onMove(id, index + 1)
                } label: {
                    Text("Move Down", bundle: .module)
                }
            }
        }
        if let remove = removal(of: id) {
            Button(action: remove) { Text("Remove", bundle: .module) }
        }
    }
}
