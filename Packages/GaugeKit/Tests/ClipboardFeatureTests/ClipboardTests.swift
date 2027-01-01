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

    /// Turned off, or with nothing in the queue, the keys stay with other apps.
    @Test(arguments: [false, true])
    func itsShortcutsAnswerOnlyWhenTheyDoSomething(isEnabled: Bool) {
        let tool = tool()
        tool.isEnabled = isEnabled
        #expect(tool.shortcuts.map(\.id) == ["clipboard.show", "clipboard.pasteNext"])
        #expect(tool.shortcuts.map { String(localized: $0.title) } == ["Show History", "Paste Next"])
        #expect(tool.shortcuts.allSatisfy { $0.detail != nil })
        #expect(tool.shortcuts.map { $0.isActive() } == [isEnabled, false])
        tool.isEnabled.toggle()
        #expect(tool.shortcuts.map { $0.isActive() } == [!isEnabled, false])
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
        #expect(tool.primaryAction == nil)
    }

    private func title(_ tool: Clipboard) -> [String] {
        tool.menu.map { entry in
            if case .action(let title, _, _) = entry { title } else { "" }
        }
    }

    /// A tool whose panel never shows.
    private func tool(_ harness: RecorderHarness) -> Clipboard {
        Clipboard(
            settings: harness.settings, recorder: harness.recorder, desktop: PanelDesktop(takeKeys: { _ in }),
            readText: { _ in nil })
    }

    @Test func itsMenuPausesAndResumes() async throws {
        try await RecorderHarness.run { harness async throws in
            let tool = tool(harness)
            #expect(title(tool) == ["Show History", "Pause Saving"])
            guard case .action(_, _, let pause) = tool.menu.last else { return }
            pause()
            #expect(harness.recorder.status == .paused)
            #expect(title(tool) == ["Show History", "Resume Saving"])
            guard case .action(_, _, let resume) = tool.menu.last else { return }
            resume()
            #expect(harness.recorder.status == .saving)
        }
    }

    /// The icon, the shortcut and the menu, which shows the shortcut's keys.
    @Test func allThreeOpenTheHistoryAndCloseIt() async throws {
        try await RecorderHarness.run { harness async throws in
            let tool = tool(harness)
            let panel = try #require(tool.panel)
            guard case .action(_, let id, let show) = tool.menu.first else { return }
            #expect(id == "clipboard.show")
            for run in [try #require(tool.primaryAction), try #require(tool.shortcuts.first).action, show] {
                run()
                #expect(panel.isOpen)
                run()
                #expect(!panel.isOpen)
            }
        }
    }

    @Test func turnedOffItClosesTheHistory() async throws {
        try await RecorderHarness.run { harness async throws in
            let tool = tool(harness)
            tool.panel?.open()
            #expect(tool.panel?.isOpen == true)
            tool.isEnabled = false
            #expect(tool.panel?.isOpen == false)
        }
    }

    /// From the same app as with the shortcut. Turned off, nothing watches the pointer any more.
    @Test func thePointerAtTheEdgeOpensTheHistory() async throws {
        try await RecorderHarness.run { harness async throws in
            let edge = EdgeHarness()
            harness.settings.opensAtEdge = true
            harness.mac.front = 501
            let tool = Clipboard(
                settings: harness.settings, recorder: harness.recorder, desktop: PanelDesktop(takeKeys: { _ in }),
                edgeDesktop: edge.desktop, readText: { _ in nil })
            tool.isEnabled = true
            await edge.move(700, 0)
            await edge.pass(0.3)
            #expect(tool.panel?.isOpen == true && tool.panel?.model.app == 501)
            #expect(tool.canOpenAtEdge)
            edge.changeDock(EdgeDesktop.Dock(autohides: true))
            #expect(!tool.canOpenAtEdge && !edge.isWatched)
            edge.changeDock(EdgeDesktop.Dock())
            #expect(edge.isWatched)
            // Nobody told of this one.
            edge.dock = EdgeDesktop.Dock(autohides: true)
            tool.checkEdge()
            #expect(!tool.canOpenAtEdge && !edge.isWatched)
            edge.dock = EdgeDesktop.Dock()
            tool.checkEdge()
            #expect(tool.canOpenAtEdge && edge.isWatched)
            tool.isEnabled = false
            #expect(!edge.isWatched && tool.panel?.isOpen == false)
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
        #expect(tool.tabs.map(\.id) == ["general", "links"])
        #expect(tool.tabs.map { String(localized: $0.title) } == ["General", "Links"])
        let page = HostedView(form: try #require(tool.tabs.first).content)
        let elements = try await page.elements()
        #expect(elements.map(\.spoken).filter { !$0.isEmpty } == ["Show in menu bar", "1"])
        let box = try #require(elements.first { $0.role == NSAccessibility.Role.checkBox.rawValue })
        box.press { !tool.isInMenuBar }
        #expect(!tool.isInMenuBar)
    }
}
