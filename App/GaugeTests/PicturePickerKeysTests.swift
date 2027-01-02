import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

/// Pins that the arrow keys go where they point among the tiles of a style or a look, with the keys
/// themselves: SwiftUI mirrors the tiles for languages written from right to left, not the arrows.
@Suite(.showsNothing, .serialized) @MainActor struct PicturePickerKeysTests {
    @Test(arguments: [LayoutDirection.leftToRight, .rightToLeft])
    func arrowsGoWhereTheyPoint(direction: LayoutDirection) async throws {
        let model = Choices()
        let window = ActiveApp.Window(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: Tiles(model: model).environment(\.layoutDirection, direction))
        try await ActiveApp.pretending {
            try await ActiveApp.bringToFront(window)
            // Tab stops here only with Keyboard Navigation on in System Settings, so the view that
            // SwiftUI has for the keyboard gets it directly.
            let keyboard = window.contentView?.subviews.first { "\(type(of: $0))".contains("KeyViewProxy") }
            let place: NSView = try #require(keyboard)
            window.makeFirstResponder(place)
            // SwiftUI moves its own focus there in the next update.
            try await Task.sleep(for: .milliseconds(200))
            let (forward, back) = direction == .leftToRight ? (Arrow.right, Arrow.left) : (.left, .right)
            let steps = [(forward, "two"), (forward, "three"), (back, "two"), (back, "one"), (back, "one")]
            for (arrow, expected) in steps {
                try await ActiveApp.press(arrow.characters, code: arrow.code, in: window)
                #expect(model.selected == expected)
            }
        }
    }

    private enum Arrow {
        case left, right

        var characters: String { self == .left ? "\u{F702}" : "\u{F703}" }
        var code: UInt16 { self == .left ? 123 : 124 }
    }
}

@MainActor @Observable
private final class Choices {
    var selected = "one"
}

private struct Tiles: View {
    struct Choice: Identifiable {
        let id: String
    }

    let model: Choices

    var body: some View {
        PicturePicker(
            Text(verbatim: "Style"), choices: ["one", "two", "three"].map(Choice.init), selected: model.selected,
            columns: 3, name: { Text(verbatim: $0.id) }, select: { model.selected = $0.id },
            picture: { _ in Color.gray }
        )
        .padding(30)
        .frame(width: 400, height: 200)
    }
}
