import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@Suite @MainActor struct ViewRendererTests {
    @Test(arguments: [false, true])
    func drawsAViewAtTheSizeAskedFor(isDark: Bool) throws {
        let image = try #require(
            ViewRenderer.image(of: Color.red, width: 100, height: 40, isDark: isDark))
        #expect(image.size == CGSize(width: 100, height: 40))
        #expect(image.pixelsWide >= 100 && image.pixelsHigh >= 40)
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
