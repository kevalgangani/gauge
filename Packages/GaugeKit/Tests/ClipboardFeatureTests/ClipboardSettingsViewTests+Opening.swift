import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Opening the history, and the permissions.
extension ClipboardSettingsViewTests {
    @Test func theEdgeRowSaysWhyItIsOff() async throws {
        try await SettingsPages.run(dock: EdgeDesktop.Dock(autohides: true)) { pages in
            pages.settings.opensAtEdge = true
            let page = try pages.open("general")
            #expect(try await page.says("the Dock comes out there"))
            let row = try await page.control(.checkBox, "Open at the edge of the screen")
            #expect(!row.isEnabled && row.text == "0")
            // Nobody told of this; the page asks when it appears.
            #expect(pages.settings.opensAtEdge)
            pages.edge.dock = EdgeDesktop.Dock()
            let again = try pages.open("general")
            #expect(try await again.says("A full Dock leaves little of it free."))
            let free = try await again.control(.checkBox, "Open at the edge of the screen")
            #expect(free.isEnabled && free.text == "1")
            free.press { !pages.settings.opensAtEdge }
            #expect(!pages.settings.opensAtEdge)
        }
    }

    @Test func theShortcutRowSaysWhatItTakes() throws {
        let tool = Clipboard(settings: ClipboardSettings(defaults: TestDefaults().defaults), readText: { _ in nil })
        let detail = String(localized: try #require(tool.shortcuts.first?.detail))
        #expect(detail.contains("instead of what the app does with these keys"))
        #expect(detail.contains("⇧⌘V is often Paste and Match Style"))
    }

    /// Opening the page asks for nothing.
    @Test(arguments: [PasteboardAccess.denied, .asks]) func aMissingPermissionSaysWhatDoesNotWork(
        access: PasteboardAccess
    ) async throws {
        try await SettingsPages.run(access: access) { pages in
            pages.harness.mac.hasAccessibility = false
            let page = try pages.open("general")
            #expect(try await page.says("Not saving yet. Gauge needs this to read what you copy."))
            #expect(try await page.says("Needed to paste for you. Without it, items are only copied."))
            #expect(pages.harness.mac.questions == 0)
            #expect(pages.accessibilityOpened == 0 && pages.harness.mac.settingsOpened == 0)
            let buttons = try await page.elements().filter { $0.isButton && $0.label.hasPrefix("Open System Settings") }
            try #require(buttons.count == 2)
            buttons[0].press { pages.harness.mac.settingsOpened == 1 }
            #expect(pages.accessibilityOpened == 0)
            buttons[1].press { pages.accessibilityOpened == 1 }
            #expect(pages.harness.mac.settingsOpened == 1 && pages.accessibilityOpened == 1)
            // It is noticed by itself.
            pages.harness.mac.access = .allowed
            pages.harness.mac.hasAccessibility = true
            #expect(try await page.stopsSaying("Not saving yet"))
            #expect(try await page.stopsSaying("Without it"))
            #expect(try await page.says("Allowed"))
        }
    }

    /// Gauge may not be in the list of System Settings yet. Saving stays paused through all of it.
    @Test func pausedTheSheetAsksToo() async throws {
        try await SettingsPages.run(access: .notAsked) { pages in
            let (recorder, mac) = (pages.harness.recorder, pages.harness.mac)
            recorder.isPaused = true
            let page = try pages.open("general")
            try await page.control(.button, "Continue").press { pages.tool.isSettingUp }
            #expect(pages.tool.isSettingUp && pages.tool.access?.step == .explaining && mac.questions == 0)
            pages.tool.access?.proceed()
            #expect(mac.questions == 1 && pages.tool.access?.step == .waiting)
            mac.whileAsking = { mac.access = .asks }
            await pages.harness.copy("a")
            #expect(mac.questions == 2 && pages.tool.access?.step == .allowing)
            mac.access = .allowed
            await recorder.check()
            #expect(!pages.tool.isSettingUp && recorder.isPaused && recorder.status == .paused)
            await pages.harness.copy("b")
            #expect(try await pages.harness.list().isEmpty)
            // Nothing looks at the clipboard any more.
            #expect(mac.tickers.allSatisfy { $0.interval > 60 })
        }
    }

    /// Closed before macOS asked, it isn't asked at the next copy.
    @Test func pausedAClosedSheetAsksNothing() async throws {
        try await SettingsPages.run(access: .notAsked) { pages in
            pages.harness.recorder.isPaused = true
            pages.tool.access?.open()
            pages.tool.access?.proceed()
            pages.tool.isSettingUp = false
            await pages.harness.copy("a")
            #expect(pages.harness.mac.questions == 1 && pages.harness.recorder.status == .paused)
            #expect(pages.harness.mac.tickers.allSatisfy { $0.interval > 60 })
        }
    }

    /// macOS hasn't asked yet, and the sheet says what comes before it does.
    @Test func beforeMacOSAskedTheButtonOpensTheSheet() async throws {
        try await SettingsPages.run(access: .notAsked) { pages in
            let page = try pages.open("general")
            try await page.control(.button, "Continue").press { pages.tool.isSettingUp }
            #expect(pages.tool.isSettingUp && pages.harness.mac.questions == 0)
            #expect(pages.harness.mac.settingsOpened == 0)
        }
    }
}
