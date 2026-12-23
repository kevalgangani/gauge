import AppKit
import GaugeCore
import SwiftUI

/// Rows of equal height that are reordered by dragging one anywhere along its length: it
/// lifts and follows the pointer, the other rows slide aside to show where it will go, and
/// it settles there on release. Menu Bar Order and Edit Dropdown's sections both use it, so
/// they move the same way.
///
/// The rows are drawn by this view rather than as list rows, so the drag is a plain gesture:
/// it can't miss a drop target, and nothing leaves the window.
public struct DraggableRows<Row: View>: View {
    /// The rows' ids, in order.
    let ids: [String]
    /// Every row's height, so a drag distance maps straight to a place.
    let rowHeight: CGFloat
    /// A row's content.
    let row: (_ id: String) -> Row
    /// Moves the row with `id` to `index`, when a drag ends; set with ``onMoveRow(perform:)``.
    private var onMove: (_ id: String, _ index: Int) -> Void = { _, _ in }

    /// Rows for `ids`, each `rowHeight` tall, drawn by `row`.
    public init(ids: [String], rowHeight: CGFloat, @ViewBuilder row: @escaping (_ id: String) -> Row) {
        self.ids = ids
        self.rowHeight = rowHeight
        self.row = row
    }

    /// Calls `action` with a dragged row's id and the place it was dropped at.
    public func onMoveRow(perform action: @escaping (_ id: String, _ index: Int) -> Void) -> Self {
        var copy = self
        copy.onMove = action
        return copy
    }

    /// The row being dragged: where it started and how far the pointer has moved.
    private struct Drag: Equatable {
        let id: String
        let start: Int
        var offset: CGFloat
    }

    @State private var drag: Drag?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public var body: some View {
        let order = displayedOrder
        VStack(spacing: 0) {
            ForEach(Array(order.enumerated()), id: \.element) { index, id in
                draggableRow(id, isLast: index == order.count - 1)
            }
        }
        .coordinateSpace(.named(Self.space))
        .animation(slide, value: order)
    }

    /// How the other rows make room and the dragged one settles.
    private var slide: Animation? { .listChange(reduceMotion: reduceMotion) }

    /// The order on screen: the given one, with the dragged row at the place it would drop.
    private var displayedOrder: [String] {
        guard let drag else { return ids }
        return MenuBarOrder.moving(drag.id, to: dropIndex(drag), in: ids)
    }

    private func dropIndex(_ drag: Drag) -> Int {
        MenuBarOrder.dropIndex(from: drag.start, offset: drag.offset, rowHeight: rowHeight, count: ids.count)
    }

    private func draggableRow(_ id: String, isLast: Bool) -> some View {
        let isDragged = drag?.id == id
        return row(id)
            .frame(height: rowHeight)
            .overlay(alignment: .bottom) {
                if !isLast && !isDragged { Divider() }
            }
            .background {
                if isDragged {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .padding(.horizontal, -Self.liftInset)
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                }
            }
            .offset(y: isDragged ? liftedOffset : 0)
            .zIndex(isDragged ? 1 : 0)
            // The dragged row tracks the pointer exactly; only the others animate.
            .transaction { if isDragged { $0.animation = nil } }
            .contentShape(.rect)
            // Set on every pointer move rather than pushed and popped, so the cursor can't
            // get stuck when a drag ends over another row.
            .onContinuousHover { phase in
                switch phase {
                case .active: (drag == nil ? NSCursor.openHand : NSCursor.closedHand).set()
                case .ended: if drag == nil { NSCursor.arrow.set() }
                }
            }
            .gesture(dragGesture(id))
    }

    /// The dragged row's offset from its place in the displayed order, so it stays under
    /// the pointer while the order changes beneath it.
    private var liftedOffset: CGFloat {
        guard let drag else { return 0 }
        return drag.offset - CGFloat(dropIndex(drag) - drag.start) * rowHeight
    }

    private func dragGesture(_ id: String) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if drag == nil, let start = ids.firstIndex(of: id) {
                    drag = Drag(id: id, start: start, offset: 0)
                }
                NSCursor.closedHand.set()
                drag?.offset = value.translation.height
            }
            .onEnded { _ in
                guard let finished = drag else { return }
                NSCursor.openHand.set()
                withAnimation(slide) {
                    onMove(finished.id, dropIndex(finished))
                    drag = nil
                }
            }
    }

    private static var space: String { "draggableRows" }
    /// How far the lifted row's card reaches past the row's content on each side.
    private static var liftInset: CGFloat { 6 }
}

extension Animation {
    /// How a list in Settings changes when a row is moved, added or removed: at once with Reduce
    /// Motion (`\.accessibilityReduceMotion`).
    public static func listChange(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .snappy(duration: 0.2)
    }
}

/// The handle at the end of a draggable row, showing it can be dragged.
public struct DragHandle: View {
    /// A handle.
    public init() {}

    public var body: some View {
        Image(systemName: "line.3.horizontal")
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Rows that fill a whole settings form row, such as `DraggableRows`: drawn into the form's
    /// own padding above the first row and below the last, so the list's ends are spaced like
    /// the lines between its rows. Use only inside a grouped `Form`.
    public func formListRows() -> some View {
        padding(.top, -FormListPadding.top).padding(.bottom, -FormListPadding.bottom)
    }
}

/// The padding a grouped settings form puts above and below a row's content, measured on
/// macOS 14 and later.
enum FormListPadding {
    static let top: CGFloat = 9
    static let bottom: CGFloat = 10
    /// How far above a one-line row's middle the form puts a bordered button.
    static let buttonOffset: CGFloat = 2
}

extension View {
    /// Centres a bordered button in a settings form row with a one-line label. The form lines
    /// the button's text up with the label's, which leaves the button 2 points above the row's
    /// middle. Only the drawing moves, so the row keeps its height.
    public func centeredInFormRow() -> some View {
        offset(y: FormListPadding.buttonOffset)
    }
}
