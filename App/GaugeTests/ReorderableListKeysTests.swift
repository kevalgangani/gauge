import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

/// Pins that a list in Settings can be reordered without a mouse, with the keys themselves: its handles
/// take the keyboard, and the arrow keys move their row.
@Suite(.serialized) @MainActor struct ReorderableListKeysTests {
    @Test func theArrowKeysMoveTheRowOfTheHandle() async throws {
        let model = Order()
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
            let handles = try #require(window.contentView).keyViews
            try #require(handles.count == 3)
            window.makeFirstResponder(handles[0])
            try await Task.sleep(for: .milliseconds(200))
            let steps = [
                (Key.down, "two one three"), (.down, "two three one"), (.down, "two three one"), (.up, "two one three"),
            ]
            for (key, expected) in steps {
                try await ActiveApp.press(key.characters, code: key.code, in: window)
                #expect(model.ids.joined(separator: " ") == expected)
            }
        }
    }

    private enum Key {
        case down, up  // swiftlint:disable:this identifier_name

        var characters: String { self == .down ? "\u{F701}" : "\u{F700}" }
        var code: UInt16 { self == .down ? 125 : 126 }
    }
}

@MainActor @Observable
private final class Order {
    var ids = ["one", "two", "three"]
}

private struct OrderedList: View {
    let model: Order

    var body: some View {
        Form {
            ReorderableList(
                ids: model.ids,
                onMove: { id, index in
                    model.ids.removeAll { $0 == id }
                    model.ids.insert(id, at: index)
                },
                name: { Text(verbatim: $0) }, row: { Text(verbatim: $0) })
        }
        .formStyle(.grouped)
        .frame(width: 400, height: 240)
    }
}

extension NSView {
    /// The views that SwiftUI has for the keyboard, top to bottom.
    fileprivate var keyViews: [NSView] {
        let found = subviews.flatMap { "\(type(of: $0))".contains("KeyViewProxy") ? [$0] : $0.keyViews }
        return found.sorted { $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY }
    }
}
