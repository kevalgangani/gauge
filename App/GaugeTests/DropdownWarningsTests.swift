import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// A dropdown that warns, as Battery's does, must turn back when its menu bar item does.
@MainActor
@Suite(.showsNothing) struct DropdownWarningsTests {
    @Test func aDropdownReadsTheMemoryOfTheMenuBarsItems() throws {
        let app = try #require(HostApp.delegate)
        let controller = app.settingsModel.controller
        let feature = try #require(app.settingsModel.modules.first).feature
        let popover = controller.dropdownContent(of: feature, in: NSPopover()) { _ in }
        #expect(warnings(readIn: popover) === app.warnings)
        #expect(warnings(readIn: controller.combinedContent(features: [])) === app.warnings)
        #expect(DropdownEnvironment.picture(of: feature, in: controller, isLooking: true).warnings === app.warnings)
    }

    /// What a view in the place of `content`'s dropdown reads.
    private func warnings(readIn content: PopoverContent) -> WarningStates? {
        var read: WarningStates?
        let host = NSHostingView(rootView: content.with { $0.detail = AnyView(WarningsReader { read = $0 }) })
        host.frame.size = host.fittingSize
        host.layoutSubtreeIfNeeded()
        return read
    }
}

private struct WarningsReader: View {
    let report: (WarningStates?) -> Void
    @Environment(\.warningStates) private var warnings

    var body: some View {
        report(warnings)
        return Color.clear.frame(height: 1)
    }
}
