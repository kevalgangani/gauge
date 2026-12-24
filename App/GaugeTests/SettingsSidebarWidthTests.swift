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

    /// The split view saves its width and restores it, also after the language has changed.
    @Test func theSidebarTakesTheWidthOfItsNamesWhateverWasSaved() {
        let split = NSSplitView(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        split.isVertical = true
        split.addArrangedSubview(NSView(frame: NSRect(x: 0, y: 0, width: 263, height: 500)))
        split.addArrangedSubview(NSView(frame: NSRect(x: 264, y: 0, width: 636, height: 500)))
        split.autosaveName = "gauge.test.sidebar"
        let content = NSView(frame: split.frame)
        content.addSubview(split)

        SettingsSidebarWidth.hold(214, in: content)

        #expect(split.arrangedSubviews[0].frame.width == 214)
        #expect((split.autosaveName ?? "").isEmpty)
    }

    @Test func aLongerNameWidensTheSidebarUpToALimit() {
        #expect(SettingsSidebarWidth.fitting(name: 148) == 263)
        #expect(!SettingsSidebarWidth.cuts(name: 148))
        // German's longest at the large sidebar size still fits.
        #expect(!SettingsSidebarWidth.cuts(name: 180))
        #expect(SettingsSidebarWidth.fitting(name: 200) == 300)
        #expect(SettingsSidebarWidth.cuts(name: 200))
    }
}
