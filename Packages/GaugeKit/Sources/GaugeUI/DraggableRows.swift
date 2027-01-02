import AppKit
import GaugeCore
import SwiftUI

/// Rows that are reordered by dragging one anywhere along its length: it lifts and follows the
/// pointer, the other rows slide aside to show where it will go, and it settles there on release.
/// Menu Bar Order, the sections of a dropdown, Combined's modules and Sound's apps all use it, so they move
/// the same way.
///
/// The rows are drawn by this view rather than as list rows, so the drag is a plain gesture:
/// it can't miss a drop target, and nothing leaves the window.
public struct DraggableRows<Row: View>: View {
    /// The rows' ids, in order.
    let ids: [String]
    /// How many rows stand side by side.
    let columns: Int
    /// Every row's height; nil where each is as high as its content.
    let rowHeight: CGFloat?
    /// Whether there is a line between the rows.
    let hasLines: Bool
    /// Whether the rows stay where they are for now.
    let isPaused: Bool
    /// Whether the row with an id can be lifted. Those that can't come last, and no other goes past them.
    let canMove: (_ id: String) -> Bool
    /// A row's content.
    let row: (_ id: String) -> Row
    /// Moves the row with `id` to `index`, when a drag ends; set with ``onMoveRow(perform:)``.
    private var onMove: (_ id: String, _ index: Int) -> Void = { _, _ in }

    /// Creates the rows for `ids`.
    ///
    /// - Parameters:
    ///   - ids: The rows, in order.
    ///   - columns: How many stand side by side; the second then stands beside the first.
    ///   - rowHeight: How high each row is; left out, each is as high as what `row` draws.
    ///   - hasLines: Whether there is a line between the rows, as in Settings.
    ///   - isPaused: Whether nothing can be dragged for now, as while a row is open. The rows stay the
    ///     same views, so what they hold and animate goes on.
    ///   - canMove: Whether the row with an id can be lifted. Those that can't come last.
    ///   - row: Draws the row with an id.
    public init(
        ids: [String], columns: Int = 1, rowHeight: CGFloat? = nil, hasLines: Bool = true, isPaused: Bool = false,
        canMove: @escaping (_ id: String) -> Bool = { _ in true }, @ViewBuilder row: @escaping (_ id: String) -> Row
    ) {
        self.ids = ids
        self.columns = columns
        self.rowHeight = rowHeight
        self.hasLines = hasLines
        self.isPaused = isPaused
        self.canMove = canMove
        self.row = row
    }

    /// Calls `action` with a dragged row's id and the place it was dropped at.
    public func onMoveRow(perform action: @escaping (_ id: String, _ index: Int) -> Void) -> Self {
        var copy = self
        copy.onMove = action
        return copy
    }

    /// The row being dragged, where each row was then, and how far the pointer has moved.
    private struct Drag: Equatable {
        let id: String
        let frames: [String: CGRect]
        var offset: CGSize
    }

    /// The rows' places as last drawn. Only a drag asks for them, so a change draws nothing anew.
    private final class Frames {
        var byID: [String: CGRect] = [:]
        /// The rows there are. One that is gone still fades out for a moment, and its gesture goes on until then.
        var ids: Set<String> = []
    }

    @State private var drag: Drag?
    @State private var frames = Frames()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    public var body: some View {
        let order = displayedOrder
        let layout = columns > 1 ? AnyLayout(ColumnsLayout(count: columns)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            ForEach(Array(order.enumerated()), id: \.element) { index, id in
                draggableRow(id, isLast: index == order.count - 1)
            }
        }
        .coordinateSpace(.named(Self.space))
        .animation(slide, value: order)
        .onChange(of: ids, initial: true) {
            frames.ids = Set(ids)
            guard let drag, !ids.contains(drag.id) else { return }
            // A gesture ends with its view and says nothing of that, so the next drag would go on with this one.
            self.drag = nil
            NSCursor.arrow.set()
        }
        .onChange(of: isPaused) {
            guard isPaused else { return }
            drag = nil
            if NSCursor.current == .openHand { NSCursor.arrow.set() }
        }
    }

    /// How the other rows make room and the dragged one settles.
    private var slide: Animation? { .listChange(reduceMotion: reduceMotion) }

    /// The order on screen: the given one, with the dragged row at the place it would drop.
    private var displayedOrder: [String] {
        guard let drag, let place = place(of: drag) else { return ids }
        return ListOrder.moving(drag.id, to: place.index, in: ids)
    }

    /// Where the dragged row would drop, and how far that is from where it was. Nil once the row is
    /// gone, as that of an app that quits.
    private func place(of drag: Drag) -> (index: Int, distance: CGSize)? {
        guard let start = ids.firstIndex(of: drag.id) else { return nil }
        let places = ids.map { drag.frames[$0] ?? .zero }
        let last = max(ids.lastIndex(where: canMove) ?? start, start)
        guard columns == 1 else {
            let index = Self.nearest(to: places[start].middle + drag.offset, among: places[...last]) ?? start
            return (index, places[index].middle - places[start].middle)
        }
        let heights = places.map(\.height)
        let index = min(
            ListOrder.dropIndex(from: start, offset: drag.offset.height, heights: heights.map(Double.init)), last)
        let distance =
            index < start ? -heights[index..<start].reduce(0, +) : heights[start...index].dropFirst().reduce(0, +)
        return (index, CGSize(width: 0, height: distance))
    }

    /// Which of `places` has its middle nearest to `point`.
    private static func nearest(to point: CGPoint, among places: ArraySlice<CGRect>) -> Int? {
        places.indices.min { places[$0].middle.distance(to: point) < places[$1].middle.distance(to: point) }
    }

    private func draggableRow(_ id: String, isLast: Bool) -> some View {
        let isDragged = drag?.id == id
        let canDrag = !isPaused && canMove(id)
        return row(id)
            .frame(height: rowHeight)
            .onGeometryChange(for: CGRect.self) { [space = Self.space] in
                $0.frame(in: .named(space))
            } action: { [frames] in
                frames.byID[id] = $0
            }
            .overlay(alignment: .bottom) {
                if hasLines && !isLast && !isDragged { Divider() }
            }
            .background {
                if isDragged {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .padding(.horizontal, -Self.liftInset)
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                }
            }
            .offset(isDragged ? liftedOffset : .zero)
            .zIndex(isDragged ? 1 : 0)
            // The dragged row tracks the pointer exactly; only the others animate.
            .transaction { if isDragged { $0.animation = nil } }
            .contentShape(.rect)
            // Set on every pointer move rather than pushed and popped, so the cursor can't
            // get stuck when a drag ends over another row.
            .onContinuousHover { phase in
                guard canDrag else { return }
                switch phase {
                case .active: (drag == nil ? NSCursor.openHand : NSCursor.closedHand).set()
                case .ended: if drag == nil { NSCursor.arrow.set() }
                }
            }
            .gesture(dragGesture(id), including: canDrag ? .all : .subviews)
    }

    /// The dragged row's offset from its place in the displayed order, so it stays under
    /// the pointer while the order changes beneath it.
    private var liftedOffset: CGSize {
        guard let drag, let place = place(of: drag) else { return .zero }
        // Rows in one column move up and down only. An offset is mirrored from right to left, unlike the places
        // and the pointer.
        let sideways = columns == 1 ? 0 : drag.offset.width - place.distance.width
        return CGSize(
            width: layoutDirection == .rightToLeft ? -sideways : sideways,
            height: drag.offset.height - place.distance.height)
    }

    private func dragGesture(_ id: String) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
            .onChanged { value in
                guard frames.ids.contains(id) else { return }
                if drag == nil { drag = Drag(id: id, frames: frames.byID, offset: .zero) }
                NSCursor.closedHand.set()
                drag?.offset = value.translation
            }
            .onEnded { _ in
                guard let finished = drag else { return }
                NSCursor.openHand.set()
                withAnimation(slide) {
                    if let place = place(of: finished) { onMove(finished.id, place.index) }
                    drag = nil
                }
            }
    }

    private static var space: String { "draggableRows" }
    /// How far the lifted row's card reaches past the row's content on each side.
    private static var liftInset: CGFloat { 6 }
}

extension CGRect {
    fileprivate var middle: CGPoint { CGPoint(x: midX, y: midY) }
}

extension CGPoint {
    fileprivate func distance(to other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }
    fileprivate static func + (point: CGPoint, offset: CGSize) -> CGPoint {
        CGPoint(x: point.x + offset.width, y: point.y + offset.height)
    }
    fileprivate static func - (point: CGPoint, other: CGPoint) -> CGSize {
        CGSize(width: point.x - other.x, height: point.y - other.y)
    }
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
