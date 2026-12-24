import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins the list of a module's menu bar items in Settings: what a style of the grid does to the
/// item it is picked for, what Add Item adds, and which row stays selected.
@MainActor
@Suite(.serialized)
final class ItemEditorTests {
    private let defaults = TestDefaults().defaults
    private let settings: SettingsStore
    private let controller: StatusBarController
    private let model: SettingsModel
    /// How often the menu bar was redrawn.
    private var redraws = 0

    init() throws {
        settings = SettingsStore(defaults: defaults)
        let features: [any Feature] = [EditedFeature(), EditedNetwork()]
        let sampler = Sampler()
        controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, activator: CombinedQuietActivator())
        model = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        controller.onShownModulesChange = { [weak self] _, _ in self?.redraws += 1 }
    }

    private var module: SettingsModel.Module { model.modules[0] }
    private var shownIDs: [String] { model.instances.map(\.id) }

    private func item(_ id: String) throws -> MenuBarItem { try #require(model.entry(id: id)).item }

    private func choice(_ itemID: String, _ style: MenuBarStyle) -> StyleChoice {
        StyleChoice(itemID: itemID, style: style, name: "Any")
    }

    @Test func addItemLeavesOutWhatIsOnlyRemembered() {
        let editor = ItemEditorModel(settings: model, moduleID: module.id)
        #expect(editor.addable.map(\.id).contains("cpu"))
        #expect(!editor.addable.map(\.id).contains("remembered"))
    }

    // MARK: - Picking a style

    /// Two Bars belongs to an item of its own, so picking it swaps the item, which must not show.
    @Test func aStyleOfAnotherItemTakesTheSamePlaceWithTheSameLook() {
        let look = MenuBarAppearance(color: RGBAColor(red: 1, green: 0, blue: 0), textSize: .small)
        model.setAppearance(look, instanceID: "memory")
        model.setShowValue(true, instanceID: "memory")

        let new = model.setChoice(choice("memory.usedFree", .bar), instanceID: "memory")
        #expect(new == "memory.usedFree")
        #expect(shownIDs == ["cpu", "memory.usedFree", "network"])
        #expect(controller.displayedItemIDs == ["cpu", "memory.usedFree", "network"])
        #expect(model.options(instanceID: new)?.style == .bar)
        #expect(model.options(instanceID: new)?.appearance == look)
        #expect(model.options(instanceID: new)?.showValue == true)

        // And back again.
        #expect(model.setChoice(choice("memory", .ring), instanceID: new) == "memory")
        #expect(shownIDs == ["cpu", "memory", "network"])
        #expect(model.options(instanceID: "memory")?.style == .ring)
        #expect(model.options(instanceID: "memory")?.appearance == look)
    }

    @Test func aStyleOfTheItemItselfKeepsItsID() {
        #expect(model.setChoice(choice("memory", .graph), instanceID: "memory") == "memory")
        #expect(model.options(instanceID: "memory")?.style == .graph)
        #expect(shownIDs == ["cpu", "memory", "network"])
    }

    /// The other item may be in the menu bar already; that one stays as it is.
    @Test func swappingBesideAnInstanceOfTheOtherItemAddsASecondOne() {
        let first = model.setChoice(choice("memory.usedFree", .value), instanceID: "memory")
        _ = model.addItem(module.entries[1].item, in: module)
        #expect(shownIDs == ["cpu", first, "memory", "network"])
        let second = model.setChoice(choice("memory.usedFree", .bar), instanceID: "memory")
        #expect(second == "memory.usedFree#2")
        #expect(shownIDs == ["cpu", "memory.usedFree", "memory.usedFree#2", "network"])
        #expect(model.options(instanceID: "memory.usedFree")?.style == .value)
        // Swapping the copy back leaves nothing of it behind.
        model.setAppearance(MenuBarAppearance(textSize: .small), instanceID: second)
        #expect(model.setChoice(choice("memory", .ring), instanceID: second) == "memory")
        #expect(settings.appearance(itemID: "memory.usedFree#2") == .standard)
    }

    // MARK: - Adding

    @Test func addingAShownItemGivesASecondOneInItsNextStyle() throws {
        #expect(model.addItem(try item("cpu"), in: module) == "cpu#2")
        #expect(shownIDs == ["cpu", "memory", "cpu#2", "network"])
        #expect(model.options(instanceID: "cpu")?.style == .value)
        #expect(model.options(instanceID: "cpu#2")?.style == .labelValue)
    }

    /// Every style is used once, then those of the items presented under it, then no more.
    @Test func addingGoesThroughEveryStyleOnce() throws {
        let memory = try item("memory")
        for _ in 2...StyleChoices.choices(for: memory, among: module.entries.map(\.item)).count {
            #expect(model.addItem(memory, in: module) != nil)
        }
        let styles = model.items(of: module).filter { $0.id != "cpu" }.map {
            "\($0.templateID):\(model.options(instanceID: $0.id)?.style.rawValue ?? "")"
        }
        #expect(
            styles == [
                "memory:value", "memory:labelValue", "memory:graph", "memory:ring", "memory:bar", "memory:histogram",
                "memory.usedFree:value", "memory.usedFree:bar",
            ])
        #expect(model.addItem(memory, in: module) == nil)
    }

    // MARK: - The selected row

    @Test func theFirstRowIsSelectedAndASelectionFollowsItsItem() throws {
        let editor = ItemEditorModel(settings: model, moduleID: module.id)
        #expect(editor.rows.map(\.id) == ["cpu", "memory"])
        #expect(editor.selected?.id == "cpu")
        editor.select("memory")
        editor.pick(choice("memory.usedFree", .bar))
        #expect(editor.selected?.id == "memory.usedFree")
        #expect(editor.title(of: try #require(editor.selected)).map { String(localized: $0) } == "Memory")
        #expect(editor.styleName(of: try #require(editor.selected)).map { String(localized: $0) } == "Two Bars")
        editor.add(try item("cpu"))
        #expect(editor.selected?.id == "cpu#2")
        editor.move("cpu#2", to: 0)
        #expect(editor.rows.map(\.id) == ["cpu#2", "cpu", "memory.usedFree"])
        #expect(editor.selected?.id == "cpu#2")
    }

    @Test func removingTheSelectedRowSelectsTheNext() throws {
        let editor = ItemEditorModel(settings: model, moduleID: module.id)
        editor.add(try item("cpu"))
        editor.select("memory")
        editor.remove("memory")
        #expect(editor.selected?.id == "cpu#2")
        // There is no next one after the last.
        editor.remove("cpu#2")
        #expect(editor.selected?.id == "cpu")
        editor.add(try item("memory"))
        editor.remove("cpu")
        #expect(editor.selected?.id == "memory")
        editor.remove("memory")
        #expect(editor.selected == nil)
        #expect(shownIDs == ["network"])
    }

    /// Gaps between items are arranged in General, so they aren't rows here.
    @Test func aSpacerBetweenItemsIsNoRowAndDoesNotShiftAMove() {
        model.addSpacer()
        model.moveItem("spacer", to: 1)
        let editor = ItemEditorModel(settings: model, moduleID: module.id)
        #expect(editor.rows.map(\.id) == ["cpu", "memory"])
        editor.move("cpu", to: 1)
        #expect(editor.rows.map(\.id) == ["memory", "cpu"])
    }

    // MARK: - The page

    @Test func withoutItemsThePageSaysSo() throws {
        let page = { AccessibilityElement.host(ItemEditor(model: self.model, module: self.module)) }
        var (window, root) = page()
        #expect(root.first(.group, label: "CPU, Symbol & Value")?.isSelected == true)
        #expect(root.first(.group, label: "Memory, Symbol & Value")?.isSelected == false)
        window.close()
        model.removeInstance("cpu")
        model.removeInstance("memory")
        (window, root) = page()
        defer { window.close() }
        #expect(root.all.contains { $0.text == "Nothing here is in the menu bar." })
        #expect(root.first(.radioButton, label: "Symbol & Value") == nil)
    }

    /// As in a table: a click gives the list the keyboard, so the arrow keys no longer move the
    /// sidebar. SwiftUI needs a running app for clicks, which the package's tests aren't.
    @Test func afterAClickTheArrowKeysAndDeleteActOnTheList() async throws {
        model.addItem(try item("cpu"), in: module)
        try await ActiveApp.pretending {
            let (window, root) = AccessibilityElement.host(ItemEditor(model: self.model, module: self.module))
            defer { window.close() }
            try await ActiveApp.bringToFront(window)
            let rows = ["CPU, Symbol & Value", "Memory, Symbol & Value", "CPU, Label & Value"]
            let selected = { rows.filter { root.first(.group, label: $0)?.isSelected == true } }
            #expect(selected() == [rows[0]])
            let memory = window.convertFromScreen(try #require(root.first(.group, label: rows[1])).frame)
            try await ActiveApp.click(CGPoint(x: memory.midX, y: memory.midY), in: window)
            #expect(selected() == [rows[1]])
            try await ActiveApp.press("\u{F701}", code: 125, in: window)
            #expect(selected() == [rows[2]])
            try await ActiveApp.press("\u{7F}", code: 51, in: window)
            #expect(self.shownIDs == ["cpu", "memory", "network"])
        }
    }

    // MARK: - Options

    /// macOS's colour panel reports every step of a drag, and never its end.
    @Test func aDraggedColourRedrawsTheMenuBarOnce() async throws {
        model.setAppearance(MenuBarAppearance(color: RGBAColor(red: 0, green: 0, blue: 1)), instanceID: "cpu")
        let (window, _) = AccessibilityElement.host(ItemOptions(model: model, target: .instance("cpu")))
        defer { window.close() }
        let well = try #require(window.contentView?.firstColorWell)
        redraws = 0
        for step in 1...5 {
            well.pick(NSColor(srgbRed: Double(step) / 5, green: 0, blue: 0, alpha: 1))
        }
        // Saved and shown in Settings at once.
        #expect(settings.appearance(itemID: "cpu").color == RGBAColor(red: 1, green: 0, blue: 0))
        #expect(model.options(instanceID: "cpu")?.appearance.color?.red == 1)
        #expect(redraws == 0)
        await model.settledUpdate?.value
        #expect(redraws == 1)
    }

    /// The popover's crossed-out swatch gives a clear colour, which must never be saved.
    @Test func theCrossedOutSwatchMakesAColourAutomaticAgain() async throws {
        model.setAppearance(
            MenuBarAppearance(color: RGBAColor(red: 1, green: 0, blue: 0), textSize: .small), instanceID: "cpu")
        let (window, _) = AccessibilityElement.host(ItemOptions(model: model, target: .instance("cpu")))
        defer { window.close() }
        let well = try #require(window.contentView?.firstColorWell)
        well.pick(NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        #expect(settings.appearance(itemID: "cpu").color?.hex == "#00FF00FF")
        well.pick(.clear)
        #expect(settings.appearance(itemID: "cpu") == MenuBarAppearance(textSize: .small))
        await model.settledUpdate?.value
    }

    @Test(arguments: [
        (MenuBarStyle.value, ["Colour", "Text size", "Weight"]), (.graph, ["Colour", "Width", "Show value"]),
        (.ring, ["Colour", "Show value"]), (.stack, ["Colour", "Text size", "Weight"]),
    ])
    func eachStyleHasItsOwnOptions(style: MenuBarStyle, options: [String]) {
        #expect(ItemOptions.Row.rows(for: style).map(\.rawValue) == options)
    }
}

@MainActor
private func sampleItem(
    _ id: String, _ title: LocalizedStringResource, styles: [MenuBarStyle] = MenuBarStyle.standard,
    presentedUnder: String? = nil, styleNames: [MenuBarStyle: LocalizedStringResource] = [:],
    sameDrawing: [MenuBarStyle: MenuBarStyle] = [:], isOn: Bool = true
) -> MenuBarItem {
    MenuBarItem(
        id: id, title: title, caption: title, symbolName: "circle", tint: .gray, defaultEnabled: isOn,
        supportedStyles: styles, presentedUnder: presentedUnder, styleNames: styleNames, sameDrawing: sameDrawing,
        reading: { MenuBarReading(valueText: "24%", fraction: 0.24, warningValue: nil) })
}

/// CPU, Memory, and Used and Free, which Settings shows as styles of Memory.
@MainActor
private final class EditedFeature: Feature {
    static let id: FeatureID = "edited"
    static let displayName: LocalizedStringResource = "Edited"
    static let symbolName = "circle"
    let isAvailable = true
    var menuBarItems: [MenuBarItem] {
        [
            sampleItem("cpu", "CPU"), sampleItem("memory", "Memory"),
            sampleItem(
                "memory.usedFree", "Used and Free", styles: [.value, .labelValue, .bar], presentedUnder: "memory",
                styleNames: [.value: "Stack", .bar: "Two Bars"], sameDrawing: [.labelValue: .value], isOn: false),
            MenuBarItem(
                id: "remembered", title: "Remembered", caption: "Remembered", symbolName: "circle", tint: .gray,
                defaultEnabled: false, isPresent: false, isOfferedToAdd: false,
                reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) }),
        ]
    }
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}

/// Another module, whose item must keep its place.
@MainActor
private final class EditedNetwork: Feature {
    static let id: FeatureID = "editedNetwork"
    static let displayName: LocalizedStringResource = "Network"
    static let symbolName = "circle"
    let isAvailable = true
    var menuBarItems: [MenuBarItem] { [sampleItem("network", "Network")] }
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
