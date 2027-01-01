import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins what Clipboard offers the app: its icon, its shortcuts and its Settings page.
@MainActor
@Suite(.survivesRunLoopStops) struct ClipboardTests {
    private let defaults = TestDefaults().defaults

    private func tool() -> Clipboard {
        Clipboard(settings: ClipboardSettings(defaults: defaults), readText: { _ in nil })
    }

    @Test func itsSwitchIsSaved() {
        let tool = tool()
        #expect(!tool.isEnabled)
        tool.isEnabled = true
        #expect(self.tool().isEnabled)
    }

    /// Settings records the keys of both. Neither takes them from other apps while it would do nothing: there is
    /// no history to show yet, and the queue is empty.
    @Test(arguments: [false, true])
    func itsShortcutsLeaveTheirKeysToOtherAppsUntilTheyDoSomething(isEnabled: Bool) {
        let tool = tool()
        tool.isEnabled = isEnabled
        #expect(tool.shortcuts.map(\.id) == ["clipboard.show", "clipboard.pasteNext"])
        #expect(tool.shortcuts.map { String(localized: $0.title) } == ["Show History", "Paste Next"])
        #expect(tool.shortcuts.allSatisfy { !$0.isActive() && $0.detail != nil })
    }

    @Test func itsIconIsThereAtFirstAndCanBeHidden() {
        let tool = tool()
        #expect(tool.menuBarID == "tool.clipboard")
        #expect(tool.menuBarSymbolName == "clipboard")
        #expect(String(localized: tool.menuBarTitle) == "Clipboard")
        #expect(tool.isInMenuBar)
        tool.isInMenuBar = false
        #expect(!self.tool().isInMenuBar)
    }

    /// Without a folder for it, as in tests of the app, it reads and saves nothing.
    @Test func withoutAFolderItDoesNothing() async {
        let tool = tool()
        tool.isEnabled = true
        tool.apply()
        await tool.flush()
        #expect(tool.menu.isEmpty && !tool.isMenuBarDimmed && !tool.isSettingUp)
    }

    private func title(_ tool: Clipboard) -> [String] {
        tool.menu.map { entry in
            if case .action(let title, _, _) = entry { title } else { "" }
        }
    }

    /// Without a history to show, a click opens the menu, to which the app adds the line that opens Settings.
    @Test func itsMenuPausesAndResumes() async throws {
        try await RecorderHarness.run { harness async throws in
            let tool = Clipboard(settings: harness.settings, recorder: harness.recorder, readText: { _ in nil })
            #expect(tool.primaryAction == nil)
            #expect(title(tool) == ["Pause Saving"])
            guard case .action(_, _, let pause) = tool.menu.first else { return }
            pause()
            #expect(harness.recorder.status == .paused)
            #expect(title(tool) == ["Resume Saving"])
            guard case .action(_, _, let resume) = tool.menu.first else { return }
            resume()
            #expect(harness.recorder.status == .saving)
        }
    }

    @Test func theIconIsDimmedWhilePausedOrWithoutAccess() async throws {
        try await RecorderHarness.run { harness async throws in
            let tool = Clipboard(settings: harness.settings, recorder: harness.recorder, readText: { _ in nil })
            #expect(!tool.isMenuBarDimmed)
            harness.recorder.isPaused = true
            #expect(tool.isMenuBarDimmed)
            harness.recorder.isPaused = false
            #expect(!tool.isMenuBarDimmed)
            harness.mac.access = .denied
            await harness.copy("a")
            #expect(tool.isMenuBarDimmed)
            tool.isEnabled = false
            #expect(!tool.isMenuBarDimmed)
        }
    }

    /// A picture is found by its text soon after it was copied. Pausing keeps others from being read.
    @Test func aCopiedPicturesTextIsRead() async throws {
        try await RecorderHarness.run { harness async throws in
            let reading = MadeUpReading()
            let store = harness.store.store
            let tool = Clipboard(
                settings: harness.settings, recorder: harness.recorder, store: store, isLowPower: { false },
                temporaryFolder: harness.store.parent.appending(path: "Temporary"),
                readText: { [reading] in try await reading.read($0) })
            tool.apply()
            harness.mac.copy(.copied(try ImageTextHarness.picture(1)))
            await harness.recorder.check()
            await tool.imageText?.wake()
            #expect(reading.given.count == 1)
            #expect(try await store.count(.all, kind: nil, matching: "words") == 1)
            harness.recorder.isPaused = true
            try await store.deleteImageTexts()
            tool.apply()
            await tool.imageText?.wake()
            #expect(reading.given.count == 1)
            reading.isSlow = true
            harness.recorder.isPaused = false
            #expect(await waitUntil { reading.running == 1 })
            await tool.flush()
            #expect(reading.running == 0 && reading.stopped == 1)
        }
    }

    @Test func thePageHasOnlyRowsThatDoSomething() async throws {
        let tool = tool()
        tool.isEnabled = true
        #expect(tool.tabs.map(\.id) == ["general"])
        #expect(tool.tabs.map { String(localized: $0.title) } == ["General"])
        let page = HostedView(form: try #require(tool.tabs.first).content)
        let elements = try await page.elements()
        #expect(elements.map(\.spoken).filter { !$0.isEmpty } == ["Show in menu bar", "1"])
        let box = try #require(elements.first { $0.role == NSAccessibility.Role.checkBox.rawValue })
        box.press { !tool.isInMenuBar }
        #expect(!tool.isInMenuBar)
    }
}
