import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@Suite(.survivesRunLoopStops) @MainActor struct ViewRendererTests {
    @Test(arguments: [false, true])
    func drawsAViewAtTheSizeAskedFor(isDark: Bool) throws {
        let image = try #require(
            ViewRenderer.image(of: Color.red, width: 100, height: 40, isDark: isDark))
        #expect(image.size == CGSize(width: 100, height: 40))
        // Sharp on every screen, whichever one the tests run on.
        #expect(image.pixelsWide == 200 && image.pixelsHigh == 80)
        let middle = try #require(image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2))
        #expect(middle.redComponent > 0.5 && middle.greenComponent < 0.5 && middle.alphaComponent == 1)
    }

    @Test func withoutAHeightTheViewKeepsItsOwn() throws {
        let view = VStack(spacing: 0) {
            Color.red.frame(height: 30)
            Color.blue.frame(height: 25)
        }
        let image = try #require(ViewRenderer.image(of: view, width: 80, isDark: false))
        #expect(image.size == CGSize(width: 80, height: 55))
    }

    @Test func theAppearanceReachesTheView() throws {
        struct Scheme: View {
            @Environment(\.colorScheme) private var scheme
            var body: some View { scheme == .dark ? Color.black : Color.white }
        }
        for isDark in [false, true] {
            let image = try #require(ViewRenderer.image(of: Scheme(), width: 10, height: 10, isDark: isDark))
            let color = try #require(image.colorAt(x: 0, y: 0))
            #expect((color.redComponent < 0.5) == isDark)
        }
    }

    /// A picture in the display's own colours looks different in every other app.
    @Test func coloursAreThoseOfSRGB() throws {
        let orange = Color(.sRGB, red: 1, green: 0.5, blue: 0.25)
        let image = try #require(ViewRenderer.image(of: orange, width: 10, height: 10, isDark: false))
        #expect(image.colorSpace == .sRGB)
        let color = try #require(image.color(x: 5, y: 5))
        #expect(abs(color.redComponent - 1) < 0.01)
        #expect(abs(color.greenComponent - 0.5) < 0.01)
        #expect(abs(color.blueComponent - 0.25) < 0.01)
    }

    @Test func aHostedViewIsReadAndPressed() async throws {
        struct Counter: View {
            @State private var count = 0
            var body: some View {
                Button("Add") { count += 1 }.accessibilityValue(Text(verbatim: "\(count)"))
            }
        }
        let view = HostedView(Counter())
        let button = try #require(try await view.element("Add"))
        #expect(button.isButton && button.spoken == "Add, 0")
        button.press()
        #expect(try await view.elements().map(\.spoken) == ["Add, 1"])
    }

    @Test func twoStoresDoNotShareAValue() {
        let first = TestDefaults()
        let second = TestDefaults()
        defer {
            first.cleanUp()
            second.cleanUp()
        }
        first.defaults.set("first", forKey: "owner")
        #expect(first.defaults.string(forKey: "owner") == "first")
        #expect(second.defaults.string(forKey: "owner") == nil)
    }

    @Test func cleaningUpRemovesTheStore() {
        let store = TestDefaults()
        store.defaults.set(1, forKey: "count")
        store.cleanUp()
        #expect(store.defaults.object(forKey: "count") == nil)
        #expect(UserDefaults(suiteName: store.name)?.object(forKey: "count") == nil)
    }
}
