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
        let cpu = PageFeature<CPUID>()
        cpu.itemIDs = ["cpu"]
        let memory = PageFeature<MemoryID>()
        memory.itemIDs = ["memory"]
        bench = AppPageBench([cpu, memory])
    }

    private func isSwitch(_ element: AccessibilityElement) -> Bool {
        element.role == NSAccessibility.Role.checkBox.rawValue
    }

    @Test func everythingIsThere() async throws {
        let elements = try await bench.general.elements()
        let spoken = elements.map(\.spoken)
        for text in [
            "Launch at login", "Update frequency", "Every 5, 3 or 2 seconds, or every second.", "Temperature unit",
            "Pause monitoring",
            "Items keep their last values, dimmed.", "Menu bar order", "Blank gap between items", "History",
            "Keep history", "Stored only on this Mac, for up to 30 days.", "Recorded so far",
            "Asks first. This can't be undone.", "Keyboard shortcuts",
            "Set one for each dropdown, and for Next Sound Output, Mic Mute and Keep Awake.", "Welcome window",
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
            try #require(try await page.element(segment)).press { saved() == value }
            #expect(saved() == value, "\(segment)")
        }
    }

    @Test func pausingIsShownAndNotSaved() async throws {
        let page = bench.general
        try #require(try await page.element("Pause Monitoring")).press { bench.model.isPaused }
        #expect(bench.model.isPaused)
        let elements = try await page.elements { $0.contains { $0.label == "Resume Monitoring" } }
        #expect(
            elements.contains {
                $0.spoken == "Paused. Menu bar items show their last values, dimmed, and history isn't recorded."
            })
        try #require(elements.first { $0.label == "Resume Monitoring" }).press { !bench.model.isPaused }
        #expect(!bench.model.isPaused)
    }

    @Test func historyIsTurnedOffWithItsSwitch() async throws {
        let page = bench.general
        let switches = try await page.elements().filter(isSwitch)
        try #require(switches.count == 2)
        switches[1].press { !bench.model.keepsHistory }
        #expect(bench.saved("history.enabled") as? Bool == false)
        let said = "History is off. Recorded history was deleted."
        let elements = try await page.elements { $0.contains { $0.spoken == said } }
        #expect(elements.contains { $0.spoken == said })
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
        try #require(try await page.element("Clear History")).press { page.window.attachedSheet != nil }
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
        try #require(try await bench.general.element("Show Welcome Window")).press { bench.welcome.isShowing }
        #expect(bench.welcome.isShowing)
        bench.welcomeWindow?.close()
    }

    // MARK: - Launch at login

    private func isRefusal(_ element: AccessibilityElement) -> Bool { element.spoken.contains("Registration failed.") }
    private func saysWhy(_ elements: [AccessibilityElement]) -> Bool { elements.contains(where: isRefusal) }

    /// Whether the switch comes to stand as `isOn` says.
    private func isSwitchShown(_ isOn: Bool, on page: HostedView) async throws -> Bool {
        let value = isOn ? "1" : "0"
        return try await page.elements { $0.first(where: isSwitch)?.text == value }.first(where: isSwitch)?.text
            == value
    }

    @Test func launchAtLoginRegistersAndUnregisters() async throws {
        let page = bench.general
        for isOn in [true, false] {
            let toggle = try #require(try await page.elements().first(where: isSwitch))
            toggle.press { bench.loginItem.isEnabled == isOn }
            #expect(bench.loginItem.changes.last == isOn)
            #expect(try await isSwitchShown(isOn, on: page))
        }
    }

    @Test func aRefusalIsShownAndTheSwitchStaysOff() async throws {
        bench.loginItem.error = FakeLoginItem.Failure()
        let page = bench.general
        try #require(try await page.elements().first(where: isSwitch)).press { !bench.loginItem.changes.isEmpty }
        #expect(try await page.elements(until: saysWhy).contains(where: isRefusal))
        #expect(try await isSwitchShown(false, on: page))
    }

    @Test func anApprovalThatIsMissingIsAskedFor() async throws {
        bench.loginItem.isEnabled = true
        bench.loginItem.needsApproval = true
        let elements = try await bench.general.elements()
        #expect(elements.first(where: isSwitch)?.text == "1")
        #expect(elements.contains { $0.spoken == "Approve Gauge in System Settings." })
        let open = try #require(elements.first { $0.label == "Open System Settings" })
        open.press { bench.loginItem.settingsOpened == 1 }
        #expect(bench.loginItem.settingsOpened == 1)
    }

    /// The user comes back from System Settings, where they changed it.
    @Test func theLoginItemIsReadAgainWhenTheWindowIsUsedAgain() async throws {
        bench.loginItem.error = FakeLoginItem.Failure()
        let page = bench.general
        try #require(try await page.elements().first(where: isSwitch)).press { !bench.loginItem.changes.isEmpty }
        #expect(try await page.elements(until: saysWhy).contains(where: isRefusal))
        bench.loginItem.isEnabled = true
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: page.window)
        #expect(try await isSwitchShown(true, on: page))
        // What failed before is over.
        #expect(try await !page.elements { !saysWhy($0) }.contains(where: isRefusal))
    }

    // MARK: - Menu bar order

    @Test func theOrderIsAListWithEveryItem() async throws {
        bench.model.addSpacer()
        bench.model.combined.setEnabled(true)
        bench.model.setModuleEnabled(false, "memory")
        let elements = try await bench.general.elements()
        let rows = elements.filter { !$0.actionNames.isDisjoint(with: ["Move Up", "Move Down"]) }
        // With why an item isn't in the menu bar, as the row says it.
        #expect(rows.map(\.label) == ["cpu, Symbol & Value", "memory, Symbol & Value, Off", "Gap", "Combined"])
        #expect(rows.map { $0.actionNames.contains("Remove") } == [true, true, true, false])
    }

    @Test func movingAndRemovingIsSaved() async throws {
        let page = bench.general
        let memory = try #require(try await page.element("memory"))
        #expect(memory.perform("Move Up"))
        #expect(bench.saved("menuBar.order") as? [String] == ["memory", "cpu"])
        #expect(try #require(try await page.element("cpu")).perform("Remove"))
        #expect(bench.model.instances.map(\.id) == ["memory"])
        #expect(bench.saved("item.cpu.enabled") as? Bool == false)
    }

    /// Its id and keys are those of 1.7.0's "Spacer".
    @Test func aGapIsAddedAndGetsItsWidth() async throws {
        let page = bench.general
        try #require(try await page.element("Add Gap")).press { bench.model.instances.count == 3 }
        #expect(bench.saved("menuBar.spacers") as? [String] == ["spacer"])
        #expect(bench.saved("menuBar.order") as? [String] == ["cpu", "memory", "spacer"])
        let wide = { bench.saved("item.spacer.spacerWidth") as? String == "wide" }
        try #require(try await page.element("Wide")).press(until: wide)
        #expect(wide())
        #expect(try #require(try await page.element("Gap")).perform("Remove"))
        #expect(bench.saved("menuBar.spacers") as? [String] == [])
    }
}
