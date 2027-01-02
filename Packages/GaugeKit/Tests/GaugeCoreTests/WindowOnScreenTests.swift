import CoreGraphics
import GaugeTestSupport
import Testing

/// Pins which windows the tests must not show. This opens none.
@Suite struct WindowOnScreenTests {
    private let screens = [
        CGRect(x: 0, y: 0, width: 1_440, height: 900), CGRect(x: 1_440, y: -200, width: 1_920, height: 1_080),
    ]

    private func isSeen(level: Int = 0, alpha: Double = 1, _ frame: CGRect) -> Bool {
        WindowOnScreen(number: 1, level: level, alpha: alpha, frame: frame).isSeen(on: screens)
    }

    @Test func onlyATransparentOneOrOneBesideTheScreensIsUnseen() {
        let frame = CGRect(x: 100, y: 100, width: 300, height: 200)
        #expect(isSeen(frame) && isSeen(alpha: 0.004, frame))
        #expect(!isSeen(alpha: 0, frame))
        #expect(isSeen(CGRect(x: 1_500, y: -150, width: 300, height: 200)))
        #expect(!isSeen(CGRect(x: -6_000, y: 200, width: 300, height: 200)))
    }

    /// As macOS described opening dropdowns.
    @Test func oneWithoutASizeIsSeen() {
        #expect(isSeen(alpha: 0.6, .zero))
        #expect(!isSeen(alpha: 0, .zero))
        // An item that is just put into the menu bar, or taken out.
        #expect(!isSeen(level: 25, alpha: 0.6, .zero))
    }

    @Test func itemsInTheMenuBarMayBeSeen() {
        for bar in [CGPoint.zero, CGPoint(x: 1_440, y: -200)] {
            #expect(!isSeen(level: 25, CGRect(origin: bar, size: CGSize(width: 60, height: 37))))
            // A dropdown hangs from the bar, and a notice is far below.
            #expect(isSeen(level: 25, CGRect(x: bar.x, y: bar.y + 37, width: 300, height: 400)))
            #expect(isSeen(level: 25, CGRect(x: bar.x + 600, y: bar.y + 700, width: 260, height: 64)))
            // What is at another level isn't an item.
            #expect(isSeen(level: 101, CGRect(origin: bar, size: CGSize(width: 60, height: 37))))
        }
    }
}

/// Pins that the guard lets a test alone that shows nothing.
@Suite(.showsNothing) struct ShowsNothingTests {
    @Test(arguments: 1...3) func aTestThatShowsNothingPasses(_ count: Int) async throws {
        try await Task.sleep(for: .milliseconds(20 * count))
    }
}
