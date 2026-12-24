import AppKit
import SwiftUI
import Testing

@testable import GaugeUI

/// A small symbol over a menu bar symbol, as Sound draws its warning on the crossed-out microphone.
@Suite @MainActor struct MenuBarSymbolOverlayTests {
    private static let warning = MenuBarSymbolOverlay(
        symbolName: "exclamationmark.triangle.fill", region: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5),
        heightFraction: 1)

    private func label(_ overlay: MenuBarSymbolOverlay?) -> some View {
        let reading = MenuBarReading(
            valueText: "Muted", fraction: nil, warningValue: nil, symbolName: "mic.slash.fill", symbolOverlay: overlay,
            valueLayout: .symbolOnly)
        return MenuBarLabel(
            item: .fixture(supportedStyles: [.value], reading: reading), reading: reading,
            options: MenuBarOptions(style: .value, showValue: true, warningEnabled: false, warningThreshold: 1)
        )
        .fixedSize()
    }

    private func bitmap(_ overlay: MenuBarSymbolOverlay?) throws -> NSBitmapImageRep {
        let renderer = ImageRenderer(content: label(overlay))
        renderer.scale = 4
        return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
    }

    /// Every pixel that is drawn, as its place from the left and the top.
    private func ink(_ bitmap: NSBitmapImageRep) -> Set<[Int]> {
        var found: Set<[Int]> = []
        for x in 0..<bitmap.pixelsWide {
            for y in 0..<bitmap.pixelsHigh where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 {
                found.insert([x, y])
            }
        }
        return found
    }

    /// In one colour, only the gap around it tells the small symbol from the one below.
    @Test func itIsCutOutOfTheSymbolBelow() throws {
        let plain = try bitmap(nil)
        let warned = try bitmap(Self.warning)
        #expect(plain.pixelsWide == warned.pixelsWide && plain.pixelsHigh == warned.pixelsHigh)
        let (below, both) = (ink(plain), ink(warned))
        #expect(!below.subtracting(both).isEmpty, "nothing is cut out")
        #expect(!both.subtracting(below).isEmpty, "the small symbol isn't drawn")
        // The upper left half has nothing of it.
        let isFarFromIt = { (pixel: [Int]) in pixel[0] < plain.pixelsWide / 3 || pixel[1] < plain.pixelsHigh / 3 }
        #expect(below.symmetricDifference(both).filter(isFarFromIt).isEmpty)
    }

    @Test func itMovesNeitherTheLabelsSizeNorItsBaseline() {
        let plain = NSHostingView(rootView: label(nil))
        let warned = NSHostingView(rootView: label(Self.warning))
        #expect(plain.fittingSize == warned.fittingSize)
        #expect(plain.firstBaselineOffsetFromTop == warned.firstBaselineOffsetFromTop)
    }
}
