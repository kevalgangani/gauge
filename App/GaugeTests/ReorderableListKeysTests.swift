import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

/// Pins that a list in Settings can be reordered without a mouse, with the keys themselves: its handles
/// take the keyboard, and the arrow keys move their row.
@Suite(.showsNothing, .serialized) @MainActor struct ReorderableListKeysTests {
    @Test func theArrowKeysMoveTheRowOfTheHandle() async throws {
        try await pressing([
            (.down, "two one three"), (.down, "two three one"), (.down, "two three one"), (.up, "two one three"),
            // There is nothing beside a row.
            (.left, "two one three"), (.right, "two one three"),
        ])
    }

    /// Down and up go to the line below and above, left and right to the place beside: the next one is at
    /// the left from right to left.
    @Test(arguments: [LayoutDirection.leftToRight, .rightToLeft])
    func amongColumnsAllFourArrowKeysMoveIt(direction: LayoutDirection) async throws {
        let model = Order(["one", "two", "three", "four"], columns: 2, direction: direction)
        let (next, previous) = direction == .leftToRight ? (Key.right, Key.left) : (.left, .right)
        try await pressing(
            [
                (next, "two one three four"), (.down, "two three four one"), (.down, "two three four one"),
                (previous, "two three one four"), (.up, "one two three four"), (previous, "one two three four"),
            ], model)
    }

    /// Presses the keys with the keyboard on the first handle, and compares the order after each.
    private func pressing(_ steps: [(key: Key, expected: String)], _ model: Order = Order()) async throws {
        let window = ActiveApp.Window(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 240), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: OrderedList(model: model))
        try await ActiveApp.pretending {
            try await ActiveApp.bringToFront(window)
            // Tab stops here only with Keyboard Navigation on in System Settings, so the view that SwiftUI
            // has for the keyboard gets it directly.
            let handles = try #require(window.contentView).keyViews.sorted { one, other in
                if abs(one.midY - other.midY) > 1 { return one.midY > other.midY }
                return (one.midX < other.midX) == (model.direction == .leftToRight)
            }
            try #require(handles.count == model.ids.count)
            window.makeFirstResponder(handles[0].view)
            try await Task.sleep(for: .milliseconds(200))
            for (key, expected) in steps {
                try await ActiveApp.press(key.characters, code: key.code, in: window)
                #expect(model.ids.joined(separator: " ") == expected)
            }
        }
    }

    private enum Key {
        case left, right, down, up  // swiftlint:disable:this identifier_name

        var characters: String {
            switch self {
            case .up: "\u{F700}"
            case .down: "\u{F701}"
            case .left: "\u{F702}"
            case .right: "\u{F703}"
            }
        }
        var code: UInt16 {
            switch self {
            case .left: 123
            case .right: 124
            case .down: 125
            case .up: 126
            }
        }
    }
}

@MainActor @Observable
private final class Order {
    var ids: [String]
    let columns: Int
    let direction: LayoutDirection

    init(_ ids: [String] = ["one", "two", "three"], columns: Int = 1, direction: LayoutDirection = .leftToRight) {
        (self.ids, self.columns, self.direction) = (ids, columns, direction)
    }
}

private struct OrderedList: View {
    let model: Order

    var body: some View {
        Form {
            ReorderableList(
                ids: model.ids, columns: model.columns,
                onMove: { id, index in
                    model.ids.removeAll { $0 == id }
                    model.ids.insert(id, at: index)
                },
                name: { Text(verbatim: $0) }, row: { Text(verbatim: $0) })
        }
        .formStyle(.grouped)
        .frame(width: 400, height: 240)
        .environment(\.layoutDirection, model.direction)
    }
}

/// A view that SwiftUI has for the keyboard, with its middle in the window.
private struct KeyView {
    let view: NSView
    let midX: CGFloat
    let midY: CGFloat
}

extension NSView {
    fileprivate var keyViews: [KeyView] {
        subviews.flatMap { view -> [KeyView] in
            guard "\(type(of: view))".contains("KeyViewProxy") else { return view.keyViews }
            let frame = view.convert(view.bounds, to: nil)
            return [KeyView(view: view, midX: frame.midX, midY: frame.midY)]
        }
    }
}
