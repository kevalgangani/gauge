import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins the Combined page as it is drawn: its strip, the readings with one control each, their popover,
/// and what Add Reading offers.
@MainActor
@Suite(.serialized)
final class CombinedPageTests {
    private let settings = SettingsStore(defaults: TestDefaults().defaults)
    private let alpha = CombinedTestFeature<AlphaID>(itemIDs: ["a1", "a2"])
    private let beta = CombinedTestFeature<BetaID>(itemIDs: ["b1"])
    private let model: SettingsModel

    init() {
        settings.combinedEntries = ["a1", "b1"].map { CombinedEntry(templateID: $0, style: .value) }
        settings.isCombinedEnabled = true
        let features: [any Feature] = [alpha, beta]
        model = SettingsModel(
            features: features, settings: settings, sampler: Sampler(),
            controller: StatusBarController(
                features: features, settings: settings, sampler: Sampler(), activator: CombinedQuietActivator()),
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
    }

    private var combined: CombinedSettingsModel { model.combined }

    private let hotkeys = DropdownHotkeys(featureIDs: [AlphaID.id], store: MemoryHotkeyStore(), setActions: { _ in })

    /// Runs `body` with what VoiceOver gets of `view`.
    private func read<Result>(_ view: some View, _ body: (AccessibilityElement) throws -> Result) rethrows -> Result {
        let (window, root) = AccessibilityElement.host(view.environment(hotkeys))
        defer { window.close() }
        return try body(root)
    }

    private func texts(_ view: some View) -> [String] {
        read(view) { $0.all.flatMap { [$0.text, $0.label] }.filter { !$0.isEmpty } }
    }

    /// As high as the page, so nothing of it is scrolled out of sight.
    private var page: some View { CombinedSettingsPane(model: model).frame(width: 686, height: 1_000) }

    // MARK: - The readings

    @Test func everyReadingIsARowWithOneControl() throws {
        try read(page) { root in
            for id in ["a1", "b1"] {
                let row = try #require(root.first(.group, label: "\(id), Symbol & Value"))
                #expect(row.actionNames.contains(id == "a1" ? "Move Down" : "Move Up"))
                #expect(root.first(.button, label: "\(id), Symbol & Value Options") != nil)
                #expect(root.first(.button, label: "Remove \(id), Symbol & Value") != nil)
            }
            // The style is in the control's popover, not in a menu of its own.
            #expect(root.first(.popUpButton) == nil)
        }
    }

    @Test func voiceOverReordersAndRemoves() throws {
        try read(page) { root in
            let done = try #require(root.first(.group, label: "a1, Symbol & Value")).perform("Move Down")
            #expect(done)
            #expect(settings.combinedEntries.map(\.templateID) == ["b1", "a1"])
            let isRemoved = try #require(root.first(.group, label: "b1, Symbol & Value")).perform("Remove")
            #expect(isRemoved)
            #expect(settings.combinedEntries.map(\.templateID) == ["a1"])
        }
    }

    /// An ejected disk keeps its place, to be removed or to come back.
    @Test func aReadingThatIsAwaySaysSo() {
        beta.isPresent = false
        combined.reload()
        #expect(texts(page).filter { $0 == "Not Available" }.count == 1)
    }

    // MARK: - The popover

    @Test func thePopoverHasTheStylesAndTheLook() throws {
        let reading = combined.readings[0]
        try read(CombinedReadingPopover(model: model, readingID: reading.id)) { root in
            #expect(root.first(.radioButton, label: "Symbol & Value")?.text == "1")
            #expect(root.first(.popUpButton, label: "Colour") != nil)
            #expect(root.first(.button, label: "Reset")?.isEnabled == false)
            try #require(root.first(.radioButton, label: "Graph")).press()
        }
        #expect(settings.combinedEntries.map(\.id) == ["a1:graph", "b1:value"])
        // The same row, so its popover stays.
        #expect(combined.readings[0].id == reading.id)
        read(CombinedReadingPopover(model: model, readingID: reading.id)) { root in
            #expect(root.first(.radioButton, label: "Graph")?.text == "1")
            #expect(root.all.contains { $0.label == "Width" || $0.text == "Width" })
        }
    }

    /// Each row opens its own reading's popover, and what is changed there changes that one alone.
    @Test func aRowsPopoverChangesItsOwnReading() async throws {
        let (window, root) = AccessibilityElement.host(page.environment(hotkeys))
        defer { window.close() }
        window.alphaValue = 0
        let opened = try await OpenedPopover.window(over: window) {
            try #require(root.first(.button, label: "b1, Symbol & Value Options")).press()
        }
        defer { opened.close() }
        let popover = try #require(opened.contentView)
        let options = AccessibilityElement(of: popover)
        #expect(await settles { options.first(.radioButton, label: "Small") != nil })
        try #require(options.first(.radioButton, label: "Small")).press()
        #expect(await settles { self.settings.combinedAppearance(entryID: "b1:value").textSize == .small })

        combined.setAppearance(
            MenuBarAppearance(color: RGBAColor(red: 1, green: 0, blue: 0), textSize: .small), entryID: "b1:value")
        #expect(await settles { popover.firstColorWell != nil })
        try #require(popover.firstColorWell).pick(NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        #expect(
            await settles {
                self.settings.combinedAppearance(entryID: "b1:value").color == RGBAColor(red: 0, green: 1, blue: 0)
            })
        #expect(settings.combinedAppearance(entryID: "a1:value") == .standard)
        // The menu bar's label and the page's follow.
        #expect(combined.readings.map(\.label.options.appearance.textSize) == [.regular, .small])
    }

    /// The same item can be there twice, but never twice in one style.
    @Test func aStyleOfAnotherReadingCannotBePicked() throws {
        let item = try #require(combined.addable.first?.items.first)
        combined.add(item)
        #expect(combined.readings.map(\.entryID) == ["a1:value", "b1:value", "a1:graph"])
        try read(CombinedReadingPopover(model: model, readingID: combined.readings[0].id)) { root in
            let graph = try #require(root.first(.radioButton, label: "Graph"))
            #expect(!graph.isEnabled)
        }
    }

    // MARK: - Add Reading

    @Test func addReadingListsTheModulesAndTheItemsOfOne() throws {
        try read(CombinedAddReading(combined: combined)) { root in
            #expect(root.first(.button, label: "alpha")?.isSelected == true)
            #expect(root.first(.button, label: "beta")?.isSelected == false)
            // Ticked, with its value; the hint says that it can be added again.
            #expect(root.first(.button, label: "a1")?.isSelected == true)
            #expect(root.first(.button, label: "a1")?.spoken == "a1, 1")
            #expect(root.first(.button, label: "a2")?.isSelected == false)
            #expect(root.all.contains { $0.text == "Pick a ticked one to add it again in another style." })
            #expect(root.first(.button, label: "b1") == nil)
            try #require(root.first(.button, label: "a2")).press()
        }
        #expect(settings.combinedEntries.map(\.id) == ["a1:value", "b1:value", "a2:value"])
    }

    @Test func aModuleIsChosenAtTheLeft() async throws {
        let (window, root) = AccessibilityElement.host(CombinedAddReading(combined: combined))
        defer { window.close() }
        try #require(root.first(.button, label: "beta")).press()
        #expect(await settles { root.first(.button, label: "b1") != nil })
        #expect(root.first(.button, label: "a1") == nil)
        #expect(root.first(.button, label: "beta")?.isSelected == true)
    }

    /// With the arrow keys, as in the sidebar.
    @Test func theArrowKeysChooseTheModule() async throws {
        try await ActiveApp.pretending {
            let (window, root) = AccessibilityElement.host(CombinedAddReading(combined: self.combined))
            defer { window.close() }
            try await ActiveApp.bringToFront(window)
            let alpha = window.convertFromScreen(try #require(root.first(.button, label: "alpha")).frame)
            try await ActiveApp.click(CGPoint(x: alpha.midX, y: alpha.midY), in: window)
            try await ActiveApp.press("\u{F701}", code: 125, in: window)
            #expect(await settles { root.first(.button, label: "beta")?.isSelected == true })
        }
    }

    // MARK: - The modules in the dropdown

    @Test func theModulesAreSwitchedAndOrderedInOneList() throws {
        settings.combinedDropdownModules = [BetaID.id, AlphaID.id]
        combined.reload()
        try read(page) { root in
            let names = root.all.filter { ["alpha", "beta"].contains($0.label) && $0.role == "AXCheckBox" }
            #expect(names.map(\.label) == ["beta", "alpha"] && names.allSatisfy { $0.text == "1" })
            let isMoved = try #require(root.first(.group, label: "beta")).perform("Move Down")
            #expect(isMoved)
            #expect(settings.combinedDropdownModules == [AlphaID.id, BetaID.id])
        }
        combined.setDropdownIncluded(false, featureID: AlphaID.id)
        #expect(settings.combinedDropdownModules == [BetaID.id])
        // Switched off it comes last, with nowhere to go.
        try read(page) { root in
            #expect(root.first(.checkBox, label: "alpha")?.text == "0")
            let actions = try ["alpha", "beta"].map { try #require(root.first(.group, label: $0)).actionNames }
            #expect(actions == [[], []])
        }
    }

    // MARK: - What 1.7.0 says

    @Test func itSaysWhyCombinedIsNotInTheMenuBar() {
        let off = "Combined is off. Turn it on in the sidebar to show it in the menu bar."
        let empty = "Combined has no readings to show, so it isn't in the menu bar. Add at least one below."
        #expect(!texts(page).contains(off) && !texts(page).contains(empty))
        combined.setEnabled(false)
        #expect(texts(page).contains(off))
        combined.setEnabled(true)
        for reading in combined.readings { combined.remove(reading) }
        #expect(texts(page).contains(empty))
        #expect(texts(page).contains("Add a reading below."))
    }

    /// Saved for when the module is on again, but nowhere to be seen until then.
    @Test func itSaysThatReadingsOfModulesThatAreOffAreLeftOut() {
        let note = "Readings of modules that are off are left out."
        #expect(!texts(page).contains(note))
        settings.setModuleEnabled(false, BetaID.id)
        combined.reload()
        #expect(texts(page).contains(note))
    }

    @Test func itsShortcutIsRecordedInItsRow() {
        #expect(texts(page).contains("Opens this dropdown from any app."))
        // No card with the page's name: the title bar has it.
        #expect(!texts(page).contains { $0.hasPrefix("One menu bar item that shows several readings") })
    }
}
