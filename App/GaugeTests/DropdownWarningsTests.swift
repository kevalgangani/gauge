import AppKit
import GaugeUI
import Testing

@testable import Gauge

/// A dropdown that warns, as Battery's does, must turn back when its menu bar item does.
@MainActor
@Suite struct DropdownWarningsTests {
    @Test func aDropdownReadsTheMemoryOfTheMenuBarsItems() throws {
        let app = try #require(HostApp.delegate)
        let controller = app.settingsModel.controller
        let feature = try #require(app.settingsModel.modules.first).feature
        let popover = controller.dropdownContent(of: feature, in: NSPopover()) { _ in }
        #expect(popover.warnings === app.warnings)
        #expect(DropdownEnvironment.picture(of: feature, in: controller).warnings === app.warnings)
    }
}
