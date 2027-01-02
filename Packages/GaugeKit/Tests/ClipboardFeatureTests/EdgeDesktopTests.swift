import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins how the Dock's settings are read, with settings in memory in their place.
@MainActor
@Suite struct EdgeDesktopTests {
    /// The pointer comes to the edge all day long, and each time they are needed.
    @Test func theDocksSettingsAreOpenedOnceAndReadEachTime() {
        let settings = TestDefaults().defaults
        var openings = 0
        let desktop = EdgeDesktop {
            openings += 1
            return settings
        }
        let observer = desktop.watchDock {}
        #expect(desktop.dock() == EdgeDesktop.Dock(autohides: false, isAtBottom: true))
        #expect(desktop.dockTiles() == nil)
        settings.set(true, forKey: "autohide")
        #expect(desktop.dock() == EdgeDesktop.Dock(autohides: true, isAtBottom: true))
        settings.set("left", forKey: "orientation")
        #expect(desktop.dock() == EdgeDesktop.Dock(autohides: true, isAtBottom: false))
        settings.set(false, forKey: "autohide")
        #expect(desktop.dock() == EdgeDesktop.Dock(autohides: false, isAtBottom: false))
        for key in ["persistent-apps", "persistent-others"] { settings.set([[String: Any]](), forKey: key) }
        #expect(desktop.dockTiles() != nil)
        #expect(openings == 1)
        withExtendedLifetime(observer) {}
    }

    @Test func aChangeOfTheDockIsTold() async {
        let settings = TestDefaults().defaults
        let desktop = EdgeDesktop { settings }
        var changes = 0
        let observer = desktop.watchDock { changes += 1 }
        for (count, key) in ["autohide", "orientation"].enumerated() {
            tellOfChange(of: key, in: settings)
            #expect(await waitUntil { changes == count + 1 })
        }
        withExtendedLifetime(observer) {}
    }

    /// As the real ones do by themselves.
    private func tellOfChange(of key: String, in settings: UserDefaults) {
        settings.willChangeValue(forKey: key)
        settings.didChangeValue(forKey: key)
    }
}
