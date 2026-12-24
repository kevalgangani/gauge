import GaugeUI
import Testing

@testable import NetworkFeature

/// Pure checks only: no windows, no hover, no timing. The hover, Esc and reopen rules are
/// the shared controller's, pinned in GaugeUI's `HoverPopoverStateTests`.
@MainActor
@Suite struct SideMenuControllerTests {
    private let escape: UInt16 = 53

    @Test func escapeWithoutAMenuIsLeftToTheDropdown() {
        let controller = SideMenuController()
        #expect(!controller.handleKeyDown(keyCode: escape))
        #expect(!controller.isVisible)
    }

    /// The handler set on the side menu is the shared controller's, so the row hears when
    /// the menu appears and disappears.
    @Test func handsTheVisibilityHandlerToTheSharedController() throws {
        let controller = SideMenuController()
        var reported: [Bool] = []
        controller.onVisibilityChange = { reported.append($0) }
        let handler = try #require(controller.onVisibilityChange)
        handler(true)
        handler(false)
        #expect(reported == [true, false])
        controller.onVisibilityChange = nil
        #expect(controller.onVisibilityChange == nil)
    }
}
