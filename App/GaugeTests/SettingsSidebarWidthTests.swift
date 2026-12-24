import Foundation
import Testing

@testable import Gauge

@MainActor
@Suite struct SettingsSidebarWidthTests {
    /// English and every language whose names are no longer keep the width of System Settings.
    @Test func shortNamesKeepTheStandardWidth() {
        #expect(SettingsSidebarWidth.fitting(name: 0) == 214)
        #expect(SettingsSidebarWidth.fitting(name: 90) == 214)
    }

    @Test func aLongerNameWidensTheSidebarUpToALimit() {
        #expect(SettingsSidebarWidth.fitting(name: 148) == 263)
        #expect(!SettingsSidebarWidth.cuts(name: 148))
        #expect(SettingsSidebarWidth.fitting(name: 200) == 270)
        #expect(SettingsSidebarWidth.cuts(name: 200))
    }
}
