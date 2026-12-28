import Foundation
import GaugeTestSupport
import GaugeUI
import Testing

@testable import CopyTextFeature

/// Pins the menu of the menu bar icon: what it lists and what a click does, on a made-up Mac.
@MainActor
@Suite struct CopyTextMenuTests {
    @MainActor private final class MadeUpMac {
        var isAllowed = true
        var picture: URL? = URL(filePath: "/made-up/area.png")
        var canCopyPicture = true
        var text = "Hello"
        var log: [String] = []
        var notices: [CopyTextNotice] = []

        func mac() -> CopyText.Mac {
            CopyText.Mac(
                mayTakePictures: { self.isAllowed }, askForPermission: { self.log.append("ask") },
                chooseArea: {
                    self.log.append("choose")
                    return self.picture
                },
                read: { _ in ReadText(lines: [.init(text: self.text, frame: .zero)]) }, prepare: {},
                takePicture: { kind in
                    self.log.append("take \(kind)")
                    return self.picture
                },
                copyPicture: { _ in
                    self.log.append("copy picture")
                    return self.canCopyPicture
                },
                discard: { _ in self.log.append("discard") }, copy: { self.log.append("copy \($0)") },
                show: { self.notices.append($0) }, hide: {})
        }
    }

    private let mac = MadeUpMac()
    private let defaults = TestDefaults().defaults

    private func tool(keepsRecent: Bool = false) -> CopyText {
        let tool = CopyText(settings: CopyTextSettings(defaults: defaults), mac: mac.mac())
        tool.settings.keepsRecent = keepsRecent
        return tool
    }

    private func titles(_ tool: CopyText) -> [String] {
        tool.menu.map {
            switch $0 {
            case .action(let title, _, _): title
            case .header(let title): "[\(title)]"
            case .separator: "-"
            }
        }
    }

    private func click(_ title: String, in tool: CopyText) throws {
        for case .action(title, _, let run) in tool.menu { return run() }
        Issue.record("No “\(title)” in the menu")
    }

    @Test func itListsTheCopyAndTheScreenshots() {
        #expect(titles(tool()) == ["Copy Text", "-", "Capture Area", "Capture Window", "Capture Full Screen"])
    }

    /// The menu is there to start it without a visit to Settings.
    @Test func aClickOnCopyTextTurnsItOnAndCopies() async throws {
        let tool = tool()
        #expect(!tool.isEnabled)
        try click("Copy Text", in: tool)
        #expect(await waitUntil { self.mac.log == ["choose", "copy Hello", "discard"] })
        #expect(tool.isEnabled)
        #expect(mac.notices == [.copied("Hello")])
    }

    @Test func copyTextNamesItsShortcut() {
        let tool = tool()
        guard case .action(_, let shortcutID, _) = tool.menu[0] else { return #expect(Bool(false)) }
        #expect(shortcutID == tool.shortcuts[0].id)
    }

    @Test(arguments: [("Capture Area", "area"), ("Capture Window", "window"), ("Capture Full Screen", "screen")])
    func aScreenshotGoesToTheClipboard(title: String, kind: String) async throws {
        let tool = tool()
        try click(title, in: tool)
        #expect(await waitUntil { self.mac.log == ["take \(kind)", "copy picture", "discard"] })
        #expect(mac.notices == [.screenshotCopied])
        // It has nothing to do with the text.
        #expect(!tool.isEnabled)
    }

    @Test func aCancelledScreenshotChangesNothing() async {
        mac.picture = nil
        await tool().capture(.area)
        await tool().capture(.window)
        #expect(mac.log == ["take area", "take window"])
        #expect(mac.notices.isEmpty)
    }

    /// Nobody can cancel a picture of the whole screen.
    @Test func aScreenshotThatFailsSaysSo() async {
        mac.picture = nil
        await tool().capture(.screen)
        mac.picture = URL(filePath: "/made-up/area.png")
        mac.canCopyPicture = false
        await tool().capture(.area)
        #expect(mac.notices == [.screenshotFailed, .screenshotFailed])
    }

    @Test func aScreenshotNeedsThePermissionToo() async {
        mac.isAllowed = false
        await tool().capture(.screen)
        #expect(mac.log == ["ask"])
        #expect(mac.notices == [.needsPermission])
    }

    @Test func textsAreKeptOnlyWhenWanted() async {
        let tool = tool()
        await tool.copyFromMenu()
        #expect(tool.recent.isEmpty)
        #expect(!titles(tool).contains("[Recently Copied]"))
        tool.settings.keepsRecent = true
        // Nothing to list yet.
        #expect(!titles(tool).contains("[Recently Copied]"))
        await tool.copyFromMenu()
        #expect(titles(tool).suffix(4) == ["-", "[Recently Copied]", "Hello", "Clear"])
    }

    @Test func theLastFiveAreListedNewestFirstAndEachOnce() async {
        let tool = tool(keepsRecent: true)
        for text in ["1", "2", "3", "4", "5", "6", "4"] {
            mac.text = text
            await tool.copyFromMenu()
        }
        #expect(tool.recent == ["4", "6", "5", "3", "2"])
    }

    @Test func aClickOnARecentTextCopiesAllOfItAgain() async throws {
        let tool = tool(keepsRecent: true)
        mac.text = "First line\nSecond line"
        await tool.copyFromMenu()
        mac.log = []
        try click("First line", in: tool)
        #expect(mac.log == ["copy First line\nSecond line"])
    }

    @Test func aLongTextIsCutInTheMenu() async {
        let tool = tool(keepsRecent: true)
        mac.text = String(repeating: "word ", count: 100)
        await tool.copyFromMenu()
        let title = titles(tool).first { $0.hasPrefix("word") } ?? ""
        #expect(title.count <= 41 && title.hasSuffix("…"))
    }

    /// What was copied can be private: it goes with a click, and as soon as it is no longer wanted.
    @Test func theTextsAreForgottenOnClearAndWhenTurnedOff() async throws {
        let tool = tool(keepsRecent: true)
        await tool.copyFromMenu()
        try click("Clear", in: tool)
        #expect(tool.recent.isEmpty)
        await tool.copyFromMenu()
        tool.settings.keepsRecent = false
        tool.settings.keepsRecent = true
        #expect(tool.recent.isEmpty)
    }

    /// Only the switch is saved, never a text.
    @Test func noTextIsSaved() async {
        mac.text = "a secret"
        await tool(keepsRecent: true).copyFromMenu()
        let saved = defaults.dictionaryRepresentation().values.map { String(describing: $0) }
        #expect(!saved.contains { $0.contains("a secret") })
    }

    @Test func theIconIsThereAtFirstAndCanBeHidden() {
        let tool = tool()
        #expect(tool.isInMenuBar)
        tool.isInMenuBar = false
        #expect(!tool.isInMenuBar)
        #expect(tool.menuBarID == "tool.copyText")
        let again = CopyTextSettings(defaults: defaults)
        #expect(!again.showsInMenuBar && !again.keepsRecent)
    }
}
