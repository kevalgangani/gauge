import Foundation
import Testing

@testable import GaugeUI

/// Pins where the link in a section's note leads. Notes are translated, and a tab's name must not
/// be: such a link does nothing, rather than asking macOS for an app that opens it.
@Suite struct SettingsTabLinkTests {
    @Test func everyTabHasALink() throws {
        for tab in SettingsTab.allCases {
            let link = try #require(URL(string: "tab:\(tab.rawValue)"))
            #expect(SettingsTab(link: link) == tab)
            #expect(SettingsTab.isLink(link))
        }
    }

    @Test(arguments: ["tab:optionen", "tab://options", "tab:", "TAB:optionen"])
    func anUnknownTabIsALinkToNone(text: String) throws {
        let link = try #require(URL(string: text))
        #expect(SettingsTab(link: link) == nil)
        #expect(SettingsTab.isLink(link))
    }

    @Test func otherLinksAreNotTabs() throws {
        #expect(try !SettingsTab.isLink(#require(URL(string: "https://example.com/tab:options"))))
    }
}
