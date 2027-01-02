import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins a list in Settings whose rows stand in columns, as Combined's modules do: read row by row, dragged
/// in both directions, with fewer columns where the names need the room, and rows that have no place last.
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) @MainActor struct ReorderableColumnsTests {
    private let model = ColumnsModel()

    /// The rows' names with their places from the list's top and leading edge, as VoiceOver goes through them.
    private func places(
        width: CGFloat = 600, direction: LayoutDirection = .leftToRight
    ) async throws -> [(name: String, frame: CGRect)] {
        let view = HostedView(
            ColumnsHost(model: model).environment(\.layoutDirection, direction).frame(width: width), width: width)
        let rows = try await view.elements().filter { model.ids.contains($0.label) }
        let window = view.window.frame
        return rows.map {
            ($0.label, $0.frame.offsetBy(dx: -window.minX, dy: 0))
        }
    }

    // MARK: Columns

    @Test func theRowsAreReadRowByRow() async throws {
        let rows = try await places()
        #expect(rows.map(\.name) == model.ids)
        let lines = Dictionary(grouping: rows, by: \.frame.midY).sorted { $0.key > $1.key }.map { $0.value.map(\.name) }
        #expect(lines == [["a", "b", "c"], ["d", "e", "f"], ["g"]])
        #expect(Set(rows.map(\.frame.minX)).count == 3)
        // Whole pixels, so not to the last digit.
        let widths = rows.map(\.frame.width)
        #expect((widths.max() ?? 0) - (widths.min() ?? 0) <= 1)
    }

    /// Long names, as in German, and a narrow window leave room for fewer columns. One is always there.
    @Test func fewerColumnsWhereTheNamesNeedTheRoom() async throws {
        func columns(_ width: CGFloat) async throws -> Int {
            Set(try await places(width: width).map(\.frame.minX)).count
        }
        #expect(try await columns(600) == 3)
        #expect(try await columns(120) == 2)
        #expect(try await columns(60) == 1)
        model.ids[1] = "A name as long as they are in German"
        #expect(try await columns(600) == 2)
        #expect(try await columns(200) == 1)
    }

    @Test func aRowWithoutAPlaceHasNoHandle() throws {
        model.ids = ["a"]
        func isDrawn() throws -> Bool {
            let host = ColumnsHost(model: model, isBare: true)
            return try #require(ViewRenderer.image(of: host, width: 600, isDark: false)).drawnRows() != nil
        }
        #expect(try isDrawn())
        model.fixed = ["a"]
        #expect(try !isDrawn())
    }

    /// By one place, whatever the columns: in the dropdown that is one up or one down.
    @Test func voiceOverMovesByOnePlace() async throws {
        model.fixed = ["f", "g"]
        let (window, root) = AccessibilityElement.host(ColumnsHost(model: model))
        defer { window.close() }
        let actions = model.ids.map { root.first(.group, label: $0)?.actionNames ?? [] }
        #expect(actions.first == ["Move Down"] && actions[3] == ["Move Up", "Move Down"])
        #expect(actions[4] == ["Move Up"] && actions[5].isEmpty && actions[6].isEmpty)
        let isMoved = try #require(root.first(.group, label: "a")).perform("Move Down")
        #expect(isMoved && model.ids.prefix(2) == ["b", "a"])
    }

    // MARK: Dragging

    /// Drags the middle of a row by so many columns and lines. `watch` gets where the row's red mark is drawn,
    /// and how far the pointer has moved, after each move. Accessibility frames don't show a lifted row.
    private func drag(
        _ id: String, columns: CGFloat, lines: CGFloat, direction: LayoutDirection = .leftToRight,
        watch: (@MainActor (_ mark: CGPoint, _ moved: CGSize) -> Void)? = nil
    ) async throws {
        model.marked = watch == nil ? nil : id
        try await ActiveApp.pretending {
            let window = Mouse.window(
                for: ColumnsHost(model: model).environment(\.layoutDirection, direction).frame(width: 300))
            defer { window.close() }
            try await ActiveApp.bringToFront(window)
            let content = try #require(window.contentView)
            // On a busy Mac the rows may get their places late, and a drag begins where they are.
            var place = CGRect.zero
            let isPlaced = await waitUntil(each: window.layOut) {
                place = AccessibilityElement(of: content).all.first { $0.label == id }?.frame ?? .zero
                return !place.isEmpty
            }
            try #require(isPlaced)
            let frame = window.convertFromScreen(place)
            let start = CGPoint(x: frame.midX, y: frame.midY)
            let whole = CGSize(width: columns * ColumnsHost.pitch, height: lines * ColumnsHost.rowHeight)
            let end = CGPoint(x: start.x + whole.width, y: start.y - whole.height)
            var moves: CGFloat = 0
            ActiveApp.keepInFront(window)
            try await Mouse.drag(from: start, to: end, in: window) {
                moves += 1
                guard let watch else { return }
                // SwiftUI moves the row once the run loop has turned.
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
                let share = moves / 12
                if let mark = ViewRenderer.image(of: content)?.redMark {
                    watch(mark, CGSize(width: whole.width * share, height: whole.height * share))
                }
            }
        }
    }

    @Test(arguments: [
        (id: "a", columns: 0.4, lines: 0.0, expected: "abcdefg"),
        (id: "a", columns: 0.6, lines: 0.0, expected: "bacdefg"),
        (id: "a", columns: 2.0, lines: 1.0, expected: "bcdefag"),
        (id: "a", columns: 0.0, lines: 0.6, expected: "bcdaefg"),
        (id: "f", columns: -2.0, lines: -1.0, expected: "fabcdeg"),
        (id: "g", columns: 0.0, lines: -2.0, expected: "gabcdef"),
        // Where there is no row, the nearest place counts.
        (id: "a", columns: 2.0, lines: 2.0, expected: "bcdefag"),
        (id: "c", columns: 3.0, lines: -3.0, expected: "abcdefg"),
    ])
    func aRowGoesToThePlaceItIsLetGoAt(id: String, columns: Double, lines: Double, expected: String) async throws {
        try await drag(id, columns: columns, lines: lines)
        #expect(await waitUntil { model.ids.joined() == expected }, "\(model.ids)")
    }

    /// The columns run the other way then: a drag to the left goes on in the order.
    @Test func fromRightToLeftADragToTheLeftGoesOn() async throws {
        try await drag("a", columns: -1, lines: 0, direction: .rightToLeft)
        #expect(model.ids.joined() == "bacdefg")
        try await drag("d", columns: 0, lines: -1, direction: .rightToLeft)
        #expect(model.ids.joined() == "dbacefg")
    }

    /// The others make room meanwhile, so its place changes beneath it.
    @Test(arguments: [LayoutDirection.leftToRight, .rightToLeft])
    func theLiftedRowStaysUnderThePointer(direction: LayoutDirection) async throws {
        var seen: [(mark: CGPoint, moved: CGSize)] = []
        try await drag("a", columns: direction == .leftToRight ? 1.3 : -1.3, lines: 0.7, direction: direction) {
            seen.append(($0, $1))
        }
        #expect(model.ids.joined() == "bcdeafg")
        try #require(seen.count == 12)
        for (mark, moved) in seen {
            let (first, start) = seen[0]
            let distance = CGSize(width: mark.x - first.x, height: mark.y - first.y)
            let expected = CGSize(width: moved.width - start.width, height: moved.height - start.height)
            #expect(abs(distance.width - expected.width) < 2 && abs(distance.height - expected.height) < 2, "\(seen)")
        }
    }

    /// Combined's modules that are off: none can be lifted, and none that is on goes past the end of the
    /// others, not even while it is dragged.
    @Test func aRowWithoutAPlaceIsNotLiftedAndNotPassed() async throws {
        model.fixed = ["f", "g"]
        var marks: [CGPoint] = []
        try await drag("f", columns: -1, lines: -1) { mark, _ in marks.append(mark) }
        #expect(model.ids.joined() == "abcdefg" && marks.count == 12)
        #expect(marks.allSatisfy { $0 == marks[0] })
        try await drag("a", columns: 0, lines: 2)
        #expect(model.ids.joined() == "bcdaefg")
    }
}

@MainActor @Observable
private final class ColumnsModel {
    var ids = ["a", "b", "c", "d", "e", "f", "g"]
    /// Those that have no place of their own.
    var fixed: Set<String> = []
    /// The row with a red mark.
    var marked: String?
}

private struct ColumnsHost: View {
    /// From one column to the next, and from one line to the next, at 300 points.
    static let pitch: CGFloat = (300 + ColumnsLayout.spacing) / 3
    static let rowHeight: CGFloat = 28

    let model: ColumnsModel
    /// Without the names, to look at the handles alone.
    var isBare = false

    var body: some View {
        ReorderableList(
            ids: model.ids, columns: 3, rowHeight: Self.rowHeight,
            onMove: { model.ids = ListOrder.moving($0, to: $1, in: model.ids) },
            canMove: { !model.fixed.contains($0) }, name: { Text(verbatim: $0) },
            row: { id in
                if model.marked == id {
                    Color(red: 1, green: 0, blue: 0).frame(width: 10, height: 10)
                } else {
                    Text(verbatim: isBare ? "" : id).lineLimit(1)
                }
            })
    }
}

extension NSBitmapImageRep {
    /// The middle of what is drawn in red, in points from the top left; nil without any.
    fileprivate var redMark: CGPoint? {
        let scale = CGFloat(pixelsWide) / size.width
        // The rows are at the top.
        let marked = (0..<min(pixelsHigh, Int(200 * scale))).flatMap { y in
            stride(from: 0, to: pixelsWide, by: 2).filter { x in
                guard let color = pixelColor(x: x, y: y) else { return false }
                return color.redComponent > 0.8 && color.greenComponent < 0.3 && color.blueComponent < 0.3
            }.map { (x: $0, y: y) }
        }
        guard !marked.isEmpty else { return nil }
        let count = CGFloat(marked.count) * scale
        return CGPoint(
            x: CGFloat(marked.map(\.x).reduce(0, +)) / count, y: CGFloat(marked.map(\.y).reduce(0, +)) / count)
    }
}
