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
        #expect(texts(page).filter { $0 == "Not connected" }.count == 1)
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
        #expect(await waitUntil { options.first(.radioButton, label: "Small") != nil })
        try #require(options.first(.radioButton, label: "Small")).press()
        #expect(await waitUntil { self.settings.combinedAppearance(entryID: "b1:value").textSize == .small })

        combined.setAppearance(
            MenuBarAppearance(color: RGBAColor(red: 1, green: 0, blue: 0), textSize: .small), entryID: "b1:value")
        #expect(await waitUntil { popover.firstColorWell != nil })
        try #require(popover.firstColorWell).pick(NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        #expect(
            await waitUntil {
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

    /// The list of modules. It hands its rows to VoiceOver one at a time, so they aren't among the window's
    /// elements.
    private func modules(in window: NSWindow) throws -> NSTableView {
        try #require(window.contentView?.firstTable)
    }

    private func names(in list: NSTableView) -> [String] {
        (0..<list.numberOfRows).compactMap { list.view(atColumn: 0, row: $0, makeIfNecessary: true) }
            .map { AccessibilityElement(of: $0).all.map(\.text).first { !$0.isEmpty } ?? "" }
    }

    @Test func addReadingListsTheModulesAndTheItemsOfOne() throws {
        let (window, root) = AccessibilityElement.host(CombinedAddReading(combined: combined))
        defer { window.close() }
        let list = try modules(in: window)
        #expect(names(in: list) == ["alpha", "beta"])
        #expect(root.first(.outline, label: "Modules") != nil)
        #expect(list.selectedRow == 0)
        // Ticked, with its value; the hint says that it can be added again.
        #expect(root.first(.button, label: "a1")?.isSelected == true)
        #expect(root.first(.button, label: "a1")?.spoken == "a1, 1")
        #expect(root.first(.button, label: "a2")?.isSelected == false)
        #expect(root.all.contains { $0.text == "Pick a ticked one to add it again in another style." })
        #expect(root.first(.button, label: "b1") == nil)
        try #require(root.first(.button, label: "a2")).press()
        #expect(settings.combinedEntries.map(\.id) == ["a1:value", "b1:value", "a2:value"])
    }

    /// With a click and with the arrow keys, as in the sidebar.
    @Test func aModuleIsChosenAtTheLeft() async throws {
        try await ActiveApp.pretending {
            let (window, root) = AccessibilityElement.host(CombinedAddReading(combined: self.combined))
            defer { window.close() }
            try await ActiveApp.bringToFront(window)
            let list = try self.modules(in: window)
            let beta = list.convert(list.rect(ofRow: 1), to: nil)
            try await ActiveApp.click(CGPoint(x: beta.midX, y: beta.midY), in: window)
            #expect(await waitUntil { root.first(.button, label: "b1") != nil })
            #expect(root.first(.button, label: "a1") == nil && list.selectedRow == 1)
            // Below the last one there is nothing to choose.
            let below = list.convert(CGPoint(x: list.bounds.midX, y: list.rect(ofRow: 1).maxY + 5), to: nil)
            try await ActiveApp.click(below, in: window)
            try await Task.sleep(for: .milliseconds(200))
            #expect(list.selectedRow == 1 && root.first(.button, label: "b1") != nil)
            try await ActiveApp.press("\u{F700}", code: 126, in: window)
            #expect(await waitUntil { root.first(.button, label: "a1") != nil })
            #expect(list.selectedRow == 0)
        }
    }

    /// As high as its modules, all to be seen. More than fit scroll.
    @Test func theListOfModulesIsAsHighAsItNeeds() throws {
        /// What of the list can be seen with `count` modules, and where the last one is.
        func places(_ count: Int) throws -> (visible: CGRect, last: CGRect) {
            let names = (0..<count).map {
                CombinedSettingsModel.AddableModule(id: "\($0)", feature: alpha, items: [])
            }
            let (window, _) = AccessibilityElement.host(
                AddReadingModules(modules: names, selection: .constant("0")).fixedSize())
            defer { window.close() }
            let list = try modules(in: window)
            return (list.enclosingScrollView?.documentVisibleRect ?? .zero, list.rect(ofRow: count - 1))
        }
        let few = try places(4)
        #expect(few.visible.contains(few.last) && few.visible.maxY - few.last.maxY < 20, "\(few)")
        let many = try places(30)
        #expect(!many.visible.contains(many.last) && many.visible.height <= AddReadingModules.maxHeight, "\(many)")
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

    /// As on the board: side by side, read line by line, and only those that are on have a handle.
    @Test func theModulesStandInThreeColumns() throws {
        let ids: [any CombinedTestID.Type] = [
            CPUTestID.self, GPUTestID.self, MemoryTestID.self, DiskTestID.self, SensorsTestID.self,
        ]
        func feature<ID: CombinedTestID>(_ id: ID.Type) -> any Feature {
            CombinedTestFeature<ID>(itemIDs: ["\(ID.id.rawValue)1"])
        }
        let features = ids.map { feature($0) }
        settings.combinedDropdownModules = features.prefix(3).map(\.featureID)
        let model = SettingsModel(
            features: features, settings: settings, sampler: Sampler(),
            controller: StatusBarController(
                features: features, settings: settings, sampler: Sampler(), activator: CombinedQuietActivator()),
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        let names = features.map(\.featureID.rawValue)
        try read(CombinedSettingsPane(model: model).frame(width: 686, height: 1_000)) { root in
            let rows = root.all.filter { names.contains($0.label) && $0.role == NSAccessibility.Role.group.rawValue }
            #expect(rows.map(\.label) == names)
            let lines = Dictionary(grouping: rows, by: \.frame.midY).sorted { $0.key > $1.key }.map(\.value.count)
            #expect(lines == [3, 2])
            #expect(rows.map(\.actionNames.isEmpty) == [false, false, false, true, true])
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

private enum CPUTestID: CombinedTestID { static let id: FeatureID = "cpu" }
private enum GPUTestID: CombinedTestID { static let id: FeatureID = "gpu" }
private enum MemoryTestID: CombinedTestID { static let id: FeatureID = "memory" }
private enum DiskTestID: CombinedTestID { static let id: FeatureID = "disk" }
private enum SensorsTestID: CombinedTestID { static let id: FeatureID = "sensors" }
