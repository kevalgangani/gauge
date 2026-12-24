import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins what is on the General page, as VoiceOver finds it, and that its controls save what they did
/// in 1.7.0, under the same keys.
@Suite(.serialized) @MainActor struct GeneralPageTests {
    private let bench: AppPageBench

    init() {
        let cpu = PageFeature<CPUPageID>()
        cpu.itemIDs = ["cpu"]
        let memory = PageFeature<MemoryPageID>()
        memory.itemIDs = ["memory"]
        bench = AppPageBench([cpu, memory])
    }

    private func isSwitch(_ element: AccessibilityElement) -> Bool {
        element.role == NSAccessibility.Role.checkBox.rawValue
    }

    @Test func everythingIsThere() async throws {
        let elements = try await bench.general.pageElements()
        let spoken = elements.map(\.spoken)
        for text in [
            "Launch at login", "Update frequency", "Every 5, 3, 2 or 1 seconds.", "Temperature unit",
            "Pause monitoring",
            "Items keep their last values, dimmed.", "Menu bar order", "Blank gap between items", "History",
            "Keep history", "Stored only on this Mac, for up to 30 days.", "Recorded so far",
            "Asks first. This can't be undone.", "Keyboard shortcuts",
            "For every dropdown, Next Sound Output, Mic Mute and Keep Awake.", "Welcome window",
        ] {
            #expect(spoken.contains(text), "\(text)")
        }
        for button in ["Pause Monitoring", "Add Gap", "Clear History", "Edit Shortcuts", "Show Welcome Window"] {
            #expect(elements.contains { $0.isButton && $0.label == button }, "\(button)")
        }
        // The header card is gone, and updates are on the About page.
        #expect(!spoken.contains { $0.contains("Startup, menu bar order") || $0.contains("updates") })
    }

    // MARK: - Monitoring

    @Test func theSegmentsSaveTheirChoice() async throws {
        let page = bench.general
        for (segment, key, value) in [
            ("Fast", "sampling.intervalSeconds", "1"), ("Very Slow", "sampling.intervalSeconds", "5"),
            ("Fahrenheit", "display.temperatureUnit", "fahrenheit"), ("Celsius", "display.temperatureUnit", "celsius"),
        ] {
            let saved = { bench.saved(key).map { "\($0)" } }
            try #require(try await page.pageElement(segment)).press { saved() == value }
            #expect(saved() == value, "\(segment)")
        }
    }

    @Test func pausingIsShownAndNotSaved() async throws {
        let page = bench.general
        try #require(try await page.pageElement("Pause Monitoring")).press { bench.model.isPaused }
        #expect(bench.model.isPaused)
        let elements = try await page.pageElements()
        #expect(
            elements.contains {
                $0.spoken == "Paused. Menu bar items show their last values, dimmed, and history isn't recorded."
            })
        try #require(elements.first { $0.label == "Resume Monitoring" }).press { !bench.model.isPaused }
        #expect(!bench.model.isPaused)
    }

    @Test func historyIsTurnedOffWithItsSwitch() async throws {
        let page = bench.general
        let switches = try await page.pageElements().filter(isSwitch)
        try #require(switches.count == 2)
        switches[1].press { !bench.model.keepsHistory }
        #expect(bench.saved("history.enabled") as? Bool == false)
        let elements = try await page.pageElements()
        #expect(elements.contains { $0.spoken == "History is off. Recorded history was deleted." })
        #expect(elements.first { $0.label == "Clear History" }?.isEnabled == false)
    }

    /// The question comes first; only its own button clears.
    @Test func clearingHistoryAsksFirst() async throws {
        let store = CountingHistoryStore()
        let bench = AppPageBench([], history: store)
        // The store is opened with the first change.
        bench.model.keepsHistory = false
        bench.model.keepsHistory = true
        await bench.model.historyWork?.value
        #expect(bench.model.isHistoryAvailable)
        let page = bench.general
        page.window.setFrameOrigin(CGPoint(x: -6000, y: 200))
        page.window.orderFrontRegardless()
        try #require(try await page.pageElement("Clear History")).press { page.window.attachedSheet != nil }
        let question = try #require(page.window.attachedSheet)
        let elements = { AccessibilityElement(of: question).all }
        #expect(elements().contains { $0.spoken.contains("Clear all recorded history?") })
        #expect(await store.clearCount == 0)
        try #require(elements().first { $0.isButton && $0.label == "Clear History" })
            .press { page.window.attachedSheet == nil }
        await bench.model.historyWork?.value
        #expect(await store.clearCount == 1)
    }

    @Test func theWelcomeWindowIsShownAgain() async throws {
        #expect(!bench.welcome.isShowing)
        try #require(try await bench.general.pageElement("Show Welcome Window")).press { bench.welcome.isShowing }
        #expect(bench.welcome.isShowing)
        bench.welcomeWindow?.close()
    }

    // MARK: - Launch at login

    @Test func launchAtLoginRegistersAndUnregisters() async throws {
        let page = bench.general
        for isOn in [true, false] {
            let toggle = try #require(try await page.pageElements().first(where: isSwitch))
            toggle.press { bench.loginItem.isEnabled == isOn }
            #expect(bench.loginItem.changes.last == isOn)
            #expect(try await page.pageElements().first(where: isSwitch)?.text == (isOn ? "1" : "0"))
        }
    }

    @Test func aRefusalIsShownAndTheSwitchStaysOff() async throws {
        bench.loginItem.error = FakeLoginItem.Failure()
        let page = bench.general
        try #require(try await page.pageElements().first(where: isSwitch)).press { !bench.loginItem.changes.isEmpty }
        let elements = try await page.pageElements()
        #expect(elements.contains { $0.spoken.contains("Registration failed.") })
        #expect(elements.first(where: isSwitch)?.text == "0")
    }

    @Test func anApprovalThatIsMissingIsAskedFor() async throws {
        bench.loginItem.isEnabled = true
        bench.loginItem.needsApproval = true
        let elements = try await bench.general.pageElements()
        #expect(elements.first(where: isSwitch)?.text == "1")
        #expect(elements.contains { $0.spoken == "Approve Gauge in System Settings → General → Login Items." })
        try #require(elements.first { $0.label == "Open Login Items" }).press { bench.loginItem.settingsOpened == 1 }
        #expect(bench.loginItem.settingsOpened == 1)
    }

    /// The user comes back from System Settings, where they changed it.
    @Test func theLoginItemIsReadAgainWhenTheWindowIsUsedAgain() async throws {
        bench.loginItem.error = FakeLoginItem.Failure()
        let page = bench.general
        try #require(try await page.pageElements().first(where: isSwitch)).press { !bench.loginItem.changes.isEmpty }
        #expect(try await page.pageElements().contains { $0.spoken.contains("Registration failed.") })
        bench.loginItem.isEnabled = true
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: page.window)
        let elements = try await page.pageElements()
        #expect(elements.first(where: isSwitch)?.text == "1")
        // What failed before is over.
        #expect(!elements.contains { $0.spoken.contains("Registration failed.") })
    }

    // MARK: - Menu bar order

    @Test func theOrderIsAListWithEveryItem() async throws {
        bench.model.addSpacer()
        bench.model.combined.setEnabled(true)
        bench.model.setModuleEnabled(false, "memory")
        let elements = try await bench.general.pageElements()
        let rows = elements.filter { !$0.actionNames.isDisjoint(with: ["Move Up", "Move Down"]) }
        // With why an item isn't in the menu bar, as the row says it.
        #expect(rows.map(\.label) == ["cpu, Symbol & Value", "memory, Symbol & Value, Off", "Gap", "Combined"])
        #expect(rows.map { $0.actionNames.contains("Remove") } == [true, true, true, false])
    }

    @Test func movingAndRemovingIsSaved() async throws {
        let page = bench.general
        let memory = try #require(try await page.pageElement("memory"))
        #expect(memory.perform("Move Up"))
        #expect(bench.saved("menuBar.order") as? [String] == ["memory", "cpu"])
        #expect(try #require(try await page.pageElement("cpu")).perform("Remove"))
        #expect(bench.model.instances.map(\.id) == ["memory"])
        #expect(bench.saved("item.cpu.enabled") as? Bool == false)
    }

    /// Its id and keys are those of 1.7.0's "Spacer".
    @Test func aGapIsAddedAndGetsItsWidth() async throws {
        let page = bench.general
        try #require(try await page.pageElement("Add Gap")).press { bench.model.instances.count == 3 }
        #expect(bench.saved("menuBar.spacers") as? [String] == ["spacer"])
        #expect(bench.saved("menuBar.order") as? [String] == ["cpu", "memory", "spacer"])
        let wide = { bench.saved("item.spacer.spacerWidth") as? String == "wide" }
        try #require(try await page.pageElement("Wide")).press(until: wide)
        #expect(wide())
        #expect(try #require(try await page.pageElement("Gap")).perform("Remove"))
        #expect(bench.saved("menuBar.spacers") as? [String] == [])
    }
}
