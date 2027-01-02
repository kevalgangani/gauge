import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Where the menu of the cards opens: whole, though the panel lies at the bottom of the screen.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct MenuPlacementTests {
    private let visible = CGRect(x: 0, y: 80, width: 1440, height: 790)

    private func corner(_ point: CGPoint, _ size: CGSize, mirrored: Bool = false) -> CGPoint {
        PanelPlacement.menuCorner(for: size, at: point, in: visible, isMirrored: mirrored)
    }

    @Test func aMenuWithRoomBelowOpensAtItsPoint() {
        let point = CGPoint(x: 700, y: 400)
        #expect(corner(point, CGSize(width: 200, height: 300)) == point)
    }

    @Test func oneWithoutRoomBelowIsMovedUp() {
        #expect(
            corner(CGPoint(x: 700, y: 250), CGSize(width: 200, height: 400)) == CGPoint(x: 700, y: 80 + 8 + 400))
        // One that is higher than the screen begins at its top, and macOS lets it scroll.
        #expect(corner(CGPoint(x: 700, y: 250), CGSize(width: 200, height: 900)) == CGPoint(x: 700, y: 870))
    }

    /// There a menu lies to the left of the pointer.
    @Test func fromRightToLeftItsOtherCornerIsAtThePoint() {
        let size = CGSize(width: 200, height: 400)
        #expect(corner(CGPoint(x: 700, y: 250), size, mirrored: true) == CGPoint(x: 500, y: 488))
    }

    /// The real menu, transparent. It is closed again at once.
    @Test(arguments: [false, true]) func macOSShowsAllOfIt(isMirrored: Bool) async throws {
        let screen = try #require(NSScreen.main).visibleFrame
        let window = ActiveApp.Window(
            contentRect: PanelPlacement.frame(in: screen), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .popUpMenu
        let content = NSView()
        window.contentView = content
        ActiveApp.show(window)
        defer { window.close() }
        let menu = NSMenu()
        menu.userInterfaceLayoutDirection = isMirrored ? .rightToLeft : .leftToRight
        for line in 0..<16 { menu.addItem(NSMenuItem(title: "Line \(line)", action: nil, keyEquivalent: "")) }
        let place = CGPoint(x: 400, y: content.bounds.midY)
        let point = window.convertPoint(toScreen: place)
        let frame = try #require(Self.frame(of: menu) { PanelDesktop().popUp(menu, place, content) })
        // One that is cut off is lower than it says.
        #expect(frame.height >= menu.size.height && screen.contains(frame))
        #expect(abs((isMirrored ? frame.maxX : frame.minX) - point.x) <= 1)
    }

    /// Where `menu` lies once `open` has opened it.
    private static func frame(of menu: NSMenu, _ open: () -> Void) -> CGRect? {
        nonisolated(unsafe) var frame: CGRect?
        nonisolated(unsafe) let menu = menu
        let before = NSApplication.shared.windows.filter(\.isVisible)
        nonisolated(unsafe) let known = before
        nonisolated(unsafe) var looks = 0
        // It opens only when no other test has one open, so it is looked for until it is there and lies still.
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                let last = frame
                // Another test's window is no menu as high as this one.
                frame =
                    NSApplication.shared.windows.first {
                        $0.isVisible && $0.level >= .popUpMenu && !known.contains($0)
                    }?.frame
                looks += 1
                if frame != nil && frame == last || looks > 100 { menu.cancelTrackingWithoutAnimation() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        NSWindow.whileTransparent(open)
        timer.invalidate()
        return frame
    }
}
