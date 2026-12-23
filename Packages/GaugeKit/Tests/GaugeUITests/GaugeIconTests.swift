import CoreGraphics
import Testing

@testable import GaugeUI

/// Pins Gauge's own line icons: which names are Gauge icons, that each outline stays on its
/// 24-unit grid, and that an outline scales to the rect it is drawn in.
struct GaugeIconTests {
    private static let names = [
        "gauge.cpu", "gauge.gpu", "gauge.load", "gauge.memory", "gauge.memory.pages", "gauge.temperature",
        "gauge.fans", "gauge.network", "gauge.vpn", "gauge.vpn.off", "gauge.country", "gauge.disk",
        "gauge.disk.volume", "gauge.disk.activity", "gauge.combined", "gauge.battery.full", "gauge.battery.half",
        "gauge.battery.low", "gauge.battery.charging", "gauge.battery.plugged", "gauge.general", "gauge.about",
        "gauge.app", "gauge.clock", "gauge.bluetooth",
    ]

    @Test("Every Gauge icon has an outline", arguments: names)
    func everyNameHasAnOutline(name: String) {
        #expect(GaugeIcon.isGaugeIcon(name))
        #expect(GaugeIcon.path(named: name, in: CGRect(x: 0, y: 0, width: 24, height: 24)) != nil)
    }

    @Test("Each outline stays on the 24-unit grid", arguments: names)
    func outlineStaysOnTheGrid(name: String) throws {
        let path = try #require(GaugeIcon.path(named: name, in: CGRect(x: 0, y: 0, width: 24, height: 24)))
        let bounds = path.boundingRect
        #expect(!bounds.isEmpty)
        #expect(CGRect(x: 0, y: 0, width: 24, height: 24).insetBy(dx: -0.01, dy: -0.01).contains(bounds))
    }

    @Test("An outline scales to the rect it is drawn in")
    func outlineScalesToItsRect() throws {
        let small = try #require(GaugeIcon.path(named: "gauge.cpu", in: CGRect(x: 0, y: 0, width: 24, height: 24)))
        let large = try #require(GaugeIcon.path(named: "gauge.cpu", in: CGRect(x: 10, y: 20, width: 48, height: 48)))
        #expect(abs(large.boundingRect.width - small.boundingRect.width * 2) < 0.01)
        #expect(abs(large.boundingRect.minX - (10 + small.boundingRect.minX * 2)) < 0.01)
        #expect(abs(large.boundingRect.minY - (20 + small.boundingRect.minY * 2)) < 0.01)
    }

    @Test("Other names are SF Symbols, drawn by the system")
    func otherNamesAreSystemSymbols() {
        for name in ["airpods", "keyboard", "magicmouse", "cpu", "bolt.fill"] {
            #expect(!GaugeIcon.isGaugeIcon(name))
            #expect(GaugeIcon.path(named: name, in: CGRect(x: 0, y: 0, width: 24, height: 24)) == nil)
        }
    }

    @Test("The stroke is 1.5 units of the 24-unit grid at any size")
    func strokeScalesWithSize() {
        #expect(GaugeIcon.lineWidth(forSide: 24) == 1.5)
        #expect(GaugeIcon.lineWidth(forSide: 16) == 1)
    }

    @Test("In the menu bar a Gauge icon is about 1.25 times the font size, like an SF Symbol")
    func menuBarSide() {
        #expect(MenuBarLabel.gaugeSymbolSide(fontSize: 13) == 16)
        #expect(MenuBarLabel.gaugeSymbolSide(fontSize: 11) == 14)
    }

    @Test("A heavier line can be asked for, still scaled to the size")
    func heavierLine() {
        #expect(GaugeIcon.lineWidth(forSide: 24, gridLineWidth: 2) == 2)
        #expect(GaugeIcon.lineWidth(forSide: 12, gridLineWidth: 2) == 1)
    }
}
