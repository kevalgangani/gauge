import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins that the chevron of a row stands behind the name, also when there is a line under the name.
@Suite @MainActor struct RowNameTests {
    private func picture(_ name: String, under caption: String?, hasControls: Bool) throws -> NSBitmapImageRep {
        let row = DisclosureRow(id: "row", trailingHasControls: hasControls) {
            HStack(spacing: 8) {
                Color.clear.frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: name).rowName()
                    if let caption { Text(verbatim: caption).font(.caption) }
                }
            }
        } trailing: {
            Color.clear.frame(width: 1, height: 1)
        } detail: {
            EmptyView()
        }
        .font(.callout)
        .environment(\.disclosureSelection, DisclosureSelection())
        return try #require(ViewRenderer.image(of: row, width: 292, isDark: false))
    }

    /// Where the chevron ends: the last thing drawn in the name's line.
    private func chevronEnd(_ name: String, under caption: String?, hasControls: Bool) throws -> CGFloat {
        // With a caption the name starts at the top, else it is in the icon's middle.
        let lines = caption == nil ? 4..<17 : 2..<14
        let image = try picture(name, under: caption, hasControls: hasControls)
        return try #require(image.drawnColumns(in: 0...291, rows: lines, above: 0.3)).upperBound
    }

    /// "Volume control is off to prevent echo." under "Discord": the chevron belongs to the name.
    @Test(arguments: [false, true]) func theChevronStandsBehindTheNameWhateverIsUnderIt(hasControls: Bool) throws {
        let alone = try chevronEnd("Discord", under: nil, hasControls: hasControls)
        #expect(alone < 110)
        for caption in ["On", "Volume control is off to prevent echo."] {
            #expect(try abs(chevronEnd("Discord", under: caption, hasControls: hasControls) - alone) <= 1)
        }
    }

    /// A name that needs all the room leaves some for the chevron, and is cut short itself.
    @Test func aLongNameKeepsItsChevronInTheRow() throws {
        let image = try picture(String(repeating: "Long name ", count: 8), under: "On", hasControls: false)
        func isDrawn(_ column: Int) -> Bool { image.drawnColumns(in: column...column, rows: 2..<14, above: 0.3) != nil }
        let end = try #require((250..<292).last(where: isDrawn))
        let start = try #require((250..<end).last { !isDrawn($0) })
        // The chevron, 8 points wide, stands alone: there is a gap before it.
        #expect(end >= 275 && (5...9).contains(end - start), "\(start) \(end)")
        #expect((start - 2...start).allSatisfy { !isDrawn($0) })
    }
}
