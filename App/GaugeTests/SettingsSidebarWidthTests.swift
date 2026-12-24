import AppKit
import SwiftUI
import Testing

@testable import Gauge

@MainActor
@Suite struct SettingsSidebarWidthTests {
    /// English and every language whose names are no longer keep the width of System Settings.
    @Test func shortNamesKeepTheStandardWidth() {
        #expect(SettingsSidebarWidth.fitting(name: 0) == 214)
        #expect(SettingsSidebarWidth.fitting(name: 90) == 214)
    }

    /// macOS draws the sidebar larger or smaller as System Settings says: the name is measured in the
    /// font its row has, and all of it, however little room the row leaves.
    @Test func aNameIsMeasuredInTheFontOfItsRow() async throws {
        func measured(_ font: Font, weight: Font.Weight? = nil) async throws -> CGFloat {
            var width: CGFloat = 0
            let name = Text(verbatim: "Tastaturkurzbefehle")
            let view = NSHostingView(
                rootView: name.lineLimit(1).measuringName(name) { width = $0 }.font(font).fontWeight(weight)
                    .frame(width: 40))
            view.frame = NSRect(x: 0, y: 0, width: 40, height: 40)
            view.layoutSubtreeIfNeeded()
            for _ in 0..<200 where width == 0 { try await Task.sleep(for: .milliseconds(10)) }
            return width
        }
        let small = try await measured(.system(size: 11))
        let large = try await measured(.system(size: 15))
        #expect(small > 40)
        #expect(large > small * 1.2)
        // The selected row is drawn bolder; its name is measured as before.
        #expect(try await measured(.system(size: 15), weight: .bold) == large)
    }

    @Test func aLongerNameWidensTheSidebarUpToALimit() {
        #expect(SettingsSidebarWidth.fitting(name: 148) == 263)
        #expect(!SettingsSidebarWidth.cuts(name: 148))
        #expect(SettingsSidebarWidth.fitting(name: 200) == 270)
        #expect(SettingsSidebarWidth.cuts(name: 200))
    }
}
