import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins that a tool's explanation comes up over Settings, and that quitting waits for the tools.
@MainActor
@Suite(.showsNothing, .serialized) struct ToolSetupTests {
    /// A switch that has the tool explain itself, as turning it on in the sidebar does.
    struct Page: View {
        let tool: Explaining

        var body: some View {
            Button("Turn On") { tool.isSettingUp = true }.frame(height: 200).toolSetup(tool)
        }
    }

    @Observable
    final class Explaining: SettingsTool {
        var isEnabled = true
        var isSettingUp = false
        var tabs: [SettingsToolTab] { [] }
        var setup: AnyView { AnyView(Button("Close") { self.isSettingUp = false }) }
        func apply() {}
    }

    @Test func aToolExplainsItselfInASheet() async throws {
        let tool = Explaining()
        let page = HostedView(Page(tool: tool), width: 400)
        let sheet = try await page.sheet(openedWith: "Turn On")
        #expect(AccessibilityElement(of: sheet).all.contains { $0.label == "Close" })
        tool.isSettingUp = false
        #expect(await waitUntil { page.window.attachedSheet == nil })
        page.window.close()
    }

    /// Clipboard of the app under test has no folder, so nothing of the user's can be read or opened.
    @Test func theTestHostSavesNothing() async throws {
        let app = try #require(HostApp.delegate)
        #expect(app.clipboard.menu.isEmpty)
    }

    @Test func quittingWaitsForTheToolsAndTheHistoryAtOnce() async {
        let (first, second) = (PlainTool(), PlainTool())
        var done: [String] = []
        var hasHistoryBegun = false
        first.whileFlushing = {
            // It would wait forever if the history came after it.
            #expect(await waitUntil { hasHistoryBegun })
            done.append("first")
        }
        second.whileFlushing = { done.append("second") }
        await AppDelegate.flush([first, second]) {
            hasHistoryBegun = true
            #expect(await waitUntil { done.contains("first") })
            done.append("history")
        }
        #expect(Set(done) == ["first", "second", "history"] && done.count == 3)
    }
}
