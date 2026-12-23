import Foundation
import Testing
import os

@testable import GaugeUI

@Suite @MainActor struct DropdownMenuItemTests {
    private static let missingBundleID = "invalid.gauge.tests.no-such-app"

    @Test func openApplicationItemLogsWhenAppMissing() {
        let messages = OSAllocatedUnfairLock(initialState: [String]())
        let launched = ApplicationOpener.open(bundleIdentifier: Self.missingBundleID) { message in
            messages.withLock { $0.append(message) }
        }
        #expect(!launched)
        let logged = messages.withLock { $0 }
        #expect(logged.count == 1)
        #expect(logged.first?.contains(Self.missingBundleID) == true)
    }

    @Test func openApplicationItemKeepsItsIDAndTitle() {
        let item = DropdownMenuItem.openApplication(
            id: "activityMonitor", title: "Open Activity Monitor", bundleIdentifier: "com.apple.ActivityMonitor")
        #expect(item.id == "activityMonitor")
        #expect(DropdownMenuItem.openActivityMonitor.id == "activityMonitor")
        #expect(DropdownMenuItem.openActivityMonitor.symbolName == "chart.bar")
        #expect(String(localized: item.title) == "Open Activity Monitor")
        #expect(item.shortcut == nil)
    }
}
