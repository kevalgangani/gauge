import AppKit
import Carbon.HIToolbox
import Foundation
import GaugeCore
import GaugeFeatures
import GaugeTestSupport
import GaugeUI
import HistoryKit
import HotkeyKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins where a module's dropdown hotkey goes: the module's first shown instance in menu bar
/// order, else the first related module that shows one, else nowhere, and the same while
/// monitoring is paused.
@MainActor
@Suite(.showsNothing, .serialized)
final class DropdownHotkeyTests {
    private let defaults = TestDefaults().defaults
    private let settings: SettingsStore

    init() {
        settings = SettingsStore(defaults: defaults)
    }

    private func controller() -> StatusBarController {
        StatusBarController(
            features: [HotkeyFeatureA(), HotkeyFeatureB()], settings: settings, sampler: Sampler(),
            activator: QuietActivator())
    }

    @Test func namesEachModulesHotkey() {
        #expect(DropdownHotkeys.name(for: "cpu") == "dropdown.cpu")
    }

    /// A tool's keys are Gauge's only while the tool is on.
    @Test func aToolsShortcutComesAndGoesWithTheTool() async {
        let tool = FakeTool()
        var names: Set<String> = []
        let hotkeys = DropdownHotkeys(
            featureIDs: [], shortcuts: tool.shortcuts, store: MemoryHotkeyStore(), setActions: { names = Set($0.keys) })
        hotkeys.register { _ in }
        #expect(names.isEmpty)
        for isEnabled in [true, false, true] {
            tool.isEnabled = isEnabled
            #expect(await waitUntil { names == (isEnabled ? ["tool.act"] : []) })
        }
    }

    /// Both of Clipboard's are recorded in Settings and refuse keys that are taken.
    @Test func theAppKnowsTheShortcutsOfEveryTool() {
        let app = AppDelegate()
        let ids = ["copyText.area", "clipboard.show", "clipboard.pasteNext"]
        #expect(app.dropdownHotkeys.names.suffix(3) == ids[...])
        #expect(app.settingsModel.toolShortcuts.map(\.id) == ids)
        #expect(
            app.settingsModel.toolShortcuts.map(\.appearance.symbolName) == [
                "text.viewfinder", "clipboard", "clipboard",
            ])
    }

    /// "Show History" alone could be anything's. A tool with one shortcut of its own name needs no more.
    @Test func aToolsShortcutIsCalledAfterTheTool() {
        let model = AppDelegate().settingsModel
        #expect(
            model.actionShortcuts.suffix(3).map { String(localized: $0.title) } == [
                "Copy Text", "Clipboard: Show History", "Clipboard: Paste Next from Queue",
            ])
        let keys = Hotkey(carbonKeyCode: kVK_ANSI_V, carbonModifiers: cmdKey | shiftKey)
        #expect(
            model.shortcutIsTaken(keys, by: "clipboard.show")
                == "\(keys.displayText) is already the shortcut for Clipboard: Show History.")
        #expect(
            model.shortcutIsTaken(keys, by: "copyText.area")
                == "\(keys.displayText) is already the shortcut for Copy Text.")
    }

    /// A shortcut is saved under its name, so one that lost its name would do nothing and still keep
    /// its keys from other apps.
    @Test func everyShortcutSavedBy170StillHasItsName() throws {
        let prefix = "KeyboardShortcuts_"
        let saved = try SavedSettings.from170().keys.filter { $0.hasPrefix(prefix) }.map { $0.dropFirst(prefix.count) }
        let features = FeatureRegistry.makeAll(migrating: defaults)
        let hotkeys = DropdownHotkeys(
            featureIDs: features.map(\.featureID), shortcuts: features.flatMap(\.shortcuts),
            store: MemoryHotkeyStore(), setActions: { _ in })
        #expect(saved.count == 11)
        #expect(saved.filter { !hotkeys.names.contains(String($0)) }.isEmpty)
    }

    /// A module may say which keys to press, as Sound does after Mic Mute. It asks each time, so a
    /// shortcut recorded anew or cleared is right at once.
    @Test func aModuleKnowsTheKeysOfItsShortcutsAsTheyAreNow() throws {
        let feature = HotkeyFeatureA()
        let store = MemoryHotkeyStore()
        let old = Hotkey(carbonKeyCode: 46, carbonModifiers: controlKey | optionKey)
        store.setHotkey(old, named: "a.mute")
        let shortcut = FeatureShortcut(id: "a.mute", title: "Mute") {}
        let hotkeys = DropdownHotkeys(
            featureIDs: [HotkeyFeatureA.id], shortcuts: [shortcut], store: store, setActions: { _ in })
        hotkeys.answerShortcutTexts(of: [feature, HotkeyFeatureB()])
        let text = try #require(feature.shortcutText)
        #expect(text("a.mute") == "⌃⌥M")
        #expect(text("a.other") == nil)
        let edit = hotkeys.editModel(name: shortcut.id) { _, _ in "" }
        edit.recordAndSave(Hotkey(carbonKeyCode: 96, carbonModifiers: 0))
        #expect(text("a.mute") == "F5")
        edit.recordAndSave(nil)
        #expect(text("a.mute") == nil)
    }

    @Test func targetsTheModulesFirstShownInstanceInMenuBarOrder() {
        settings.setInstanceIDs(["a1", "a1#2"], templateID: "a1")
        settings.menuBarOrder = ["b1", "a2", "a1#2", "a1"]
        let controller = controller()
        controller.reload()
        #expect(controller.hotkeyTarget(for: HotkeyFeatureA.id) == .item("a2"))
        settings.setEnabled(false, itemID: "a2")
        controller.reload()
        #expect(controller.hotkeyTarget(for: HotkeyFeatureA.id) == .item("a1#2"))
        #expect(controller.hotkeyTarget(for: HotkeyFeatureB.id) == .item("b1"))
    }

    @Test func aModuleWithNoShownInstanceDoesNothing() async {
        let controller = controller()
        settings.setModuleEnabled(false, HotkeyFeatureB.id)
        controller.reload()
        await controller.waitForItems()
        #expect(controller.hotkeyTarget(for: HotkeyFeatureB.id) == nil)
        #expect(!controller.toggleDropdown(featureID: HotkeyFeatureB.id))
        #expect(controller.shownDropdownIDs.isEmpty)
        #expect(!controller.toggleDropdown(featureID: "missing"))
    }

    /// Pressing opens the module's dropdown, closing another module's; pressing again closes it.
    @Test func togglesTheModulesDropdown() async {
        let controller = controller()
        controller.reload()
        await controller.waitForItems()
        controller.toggleDropdown(itemID: "b1")
        #expect(await waitUntil { controller.shownDropdownIDs == ["b1"] })
        #expect(controller.toggleDropdown(featureID: HotkeyFeatureA.id))
        #expect(await waitUntil { controller.shownDropdownIDs == ["a1"] })
        #expect(controller.toggleDropdown(featureID: HotkeyFeatureA.id))
        #expect(await waitUntil { controller.shownDropdownIDs.isEmpty })
    }

    /// With the module's dropdown open from another of its instances, the hotkey closes it.
    @Test func closesTheModulesDropdownOpenFromAnotherInstance() async {
        let controller = controller()
        controller.reload()
        await controller.waitForItems()
        controller.toggleDropdown(itemID: "a2")
        #expect(await waitUntil { controller.shownDropdownIDs == ["a2"] })
        controller.toggleDropdown(featureID: HotkeyFeatureA.id)
        #expect(await waitUntil { controller.shownDropdownIDs.isEmpty })
    }

    @Test func opensWhileMonitoringIsPaused() async {
        let controller = controller()
        controller.reload()
        await controller.waitForItems()
        controller.pause.toggle()
        controller.toggleDropdown(featureID: HotkeyFeatureB.id)
        #expect(await waitUntil { controller.shownDropdownIDs == ["b1"] })
        controller.toggleDropdown(featureID: HotkeyFeatureB.id)
        #expect(await waitUntil { controller.shownDropdownIDs.isEmpty })
        controller.pause.toggle()
    }

    /// Only the hotkeys of modules with a shown instance are registered, so the others don't
    /// swallow their key in every app; Combined's only while it is shown.
    @Test func registersOnlyTheHotkeysOfShownModules() {
        var registered: [[String]] = []
        let hotkeys = DropdownHotkeys(
            featureIDs: [HotkeyFeatureA.id, HotkeyFeatureB.id], store: MemoryHotkeyStore(),
            setActions: { registered.append($0.keys.sorted()) })
        hotkeys.register(toggle: { _ in })
        #expect(registered.last == [])
        hotkeys.activate(modules: [HotkeyFeatureA.id], combined: false)
        #expect(registered.last == ["dropdown.hotkeyA"])
        hotkeys.activate(modules: [HotkeyFeatureA.id, HotkeyFeatureB.id], combined: true)
        #expect(registered.last == ["dropdown.combined", "dropdown.hotkeyA", "dropdown.hotkeyB"])
        hotkeys.activate(modules: [], combined: false)
        #expect(registered.last == [])
    }

    /// A feature's own shortcut, such as Next Sound Output, is registered whether or not its
    /// module shows anything, and counts as taken when another shortcut is recorded.
    @Test func registersFeatureShortcutsAlways() {
        var registered: [String: @MainActor () -> Void] = [:]
        var ran = 0
        let shortcut = FeatureShortcut(id: "sound.nextOutput", title: "Next Sound Output") { ran += 1 }
        let hotkeys = DropdownHotkeys(
            featureIDs: [HotkeyFeatureA.id], shortcuts: [shortcut], store: MemoryHotkeyStore(),
            setActions: { registered = $0 })
        hotkeys.register(toggle: { _ in })
        #expect(registered.keys.sorted() == ["sound.nextOutput"])
        registered["sound.nextOutput"]?()
        #expect(ran == 1)
        hotkeys.activate(modules: [HotkeyFeatureA.id], combined: false)
        #expect(registered.keys.sorted() == ["dropdown.hotkeyA", "sound.nextOutput"])
        #expect(hotkeys.names.contains("sound.nextOutput"))
    }

    // MARK: Modules that can't open their own dropdown

    /// What was one module in 1.7.0 can be two now, and the shortcut belongs to the first: CPU's
    /// with only the GPU shown, or Battery's with only a Bluetooth device, or on a Mac that has no
    /// battery at all.
    @Test(arguments: [true, false])
    func opensTheRelatedModuleWhenItsOwnCannotOpen(isAvailable: Bool) async {
        let main = MainFeature(itemIDs: ["main"], isAvailable: isAvailable)
        let side = SideFeature(itemIDs: ["side"])
        settings.setEnabled(false, itemID: "main")
        let controller = StatusBarController(
            features: [main, side], settings: settings, sampler: Sampler(), activator: QuietActivator())
        var reported: Set<FeatureID> = []
        controller.onShownModulesChange = { modules, _ in reported = modules }
        controller.reload()
        await controller.waitForItems()
        #expect(controller.hotkeyTarget(for: MainFeature.id) == .related(item: "side", SideFeature.id))
        // Registered with the system, or the key would do nothing.
        #expect(reported == [MainFeature.id, SideFeature.id])
        #expect(controller.toggleDropdown(featureID: MainFeature.id))
        #expect(await waitUntil { side.isDetailOpen })
        #expect(controller.shownDropdownIDs == ["side"])
        #expect(controller.toggleDropdown(featureID: MainFeature.id))
        #expect(await waitUntil { controller.shownDropdownIDs.isEmpty })
    }

    @Test func opensItsOwnDropdownAsLongAsItHasOne() {
        let controller = StatusBarController(
            features: [MainFeature(itemIDs: ["main"]), SideFeature(itemIDs: ["side"])], settings: settings,
            sampler: Sampler())
        controller.reload()
        #expect(controller.hotkeyTarget(for: MainFeature.id) == .item("main"))
        settings.setEnabled(false, itemID: "main")
        settings.setEnabled(false, itemID: "side")
        controller.reload()
        #expect(controller.hotkeyTarget(for: MainFeature.id) == nil)
    }

    private let key = Hotkey(carbonKeyCode: 40, carbonModifiers: 256)

    private func settingsModel(_ features: [any Feature]) -> SettingsModel {
        let sampler = Sampler()
        let controller = StatusBarController(features: features, settings: settings, sampler: sampler)
        return SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
    }

    /// The shortcut of a module this Mac can't run is listed until it is cleared.
    @Test func aSavedShortcutOfAnUnavailableModuleIsListedUntilCleared() {
        let store = MemoryHotkeyStore()
        store.setHotkey(key, named: "dropdown.main")
        let hotkeys = DropdownHotkeys(featureIDs: [MainFeature.id, SideFeature.id], store: store, setActions: { _ in })
        let model = settingsModel([MainFeature(itemIDs: ["main"], isAvailable: false), SideFeature(itemIDs: ["side"])])
        #expect(model.modulesWithHotkeyRow(hotkeys).map(\.id) == [MainFeature.id, SideFeature.id])
        hotkeys.editModel(name: "dropdown.main", refusalText: model.shortcutIsTaken).recordAndSave(nil)
        #expect(model.modulesWithHotkeyRow(hotkeys).map(\.id) == [SideFeature.id])
    }

    /// Taken keys name the module, not its id, and are free again once it is cleared.
    @Test func keysOfAnUnavailableModuleAreNamedAndCanBeFreed() {
        let store = MemoryHotkeyStore()
        store.setHotkey(key, named: "dropdown.main")
        let hotkeys = DropdownHotkeys(featureIDs: [MainFeature.id, SideFeature.id], store: store, setActions: { _ in })
        let model = settingsModel([MainFeature(itemIDs: ["main"], isAvailable: false), SideFeature(itemIDs: ["side"])])
        let side = hotkeys.editModel(name: "dropdown.side", refusalText: model.shortcutIsTaken)
        side.recordAndSave(key)
        #expect(side.refusal == "\(key.displayText) already opens the Main dropdown.")
        hotkeys.editModel(name: "dropdown.main", refusalText: model.shortcutIsTaken).recordAndSave(nil)
        side.recordAndSave(key)
        #expect(side.refusal == nil && store.hotkey(named: "dropdown.side") == key)
    }

    /// The menu bar reports which modules have a shown instance after every reload.
    @Test func reportsTheModulesWithAShownInstance() {
        let controller = controller()
        var reported: (modules: Set<FeatureID>, combined: Bool)?
        controller.onShownModulesChange = { reported = ($0, $1) }
        controller.reload()
        #expect(reported?.modules == [HotkeyFeatureA.id, HotkeyFeatureB.id])
        #expect(reported?.combined == false)
        settings.setModuleEnabled(false, HotkeyFeatureB.id)
        controller.reload()
        #expect(reported?.modules == [HotkeyFeatureA.id])
        settings.setEnabled(false, itemID: "a1")
        settings.setEnabled(false, itemID: "a2")
        controller.reload()
        #expect(reported?.modules == [])
    }
}

/// A module with two items, a1 and a2, both on by default.
@MainActor
private final class HotkeyFeatureA: PlainFeature {
    static let id: FeatureID = "hotkeyA"
    static let displayName: LocalizedStringResource = "A"

    /// What the app answers for the keys of a shortcut.
    private(set) var shortcutText: ((String) -> String?)?

    func setShortcutTexts(_ text: @escaping @MainActor (_ shortcutID: String) -> String?) { shortcutText = text }

    var menuBarItems: [MenuBarItem] { ["a1", "a2"].map(makeItem) }
    var detailView: AnyView { AnyView(Color.clear.frame(width: 100, height: 40)) }
}

/// A module with one item, b1, on by default.
@MainActor
private final class HotkeyFeatureB: PlainFeature {
    static let id: FeatureID = "hotkeyB"
    static let displayName: LocalizedStringResource = "B"

    var menuBarItems: [MenuBarItem] { [makeItem("b1")] }
    var detailView: AnyView { AnyView(Color.clear.frame(width: 100, height: 40)) }
}

@MainActor private func makeItem(_ id: String) -> MenuBarItem {
    MenuBarItem(
        id: id, title: "Item", caption: "Item", symbolName: "circle", tint: .gray, defaultEnabled: true,
        reading: { MenuBarReading(valueText: "1", fraction: nil, warningValue: nil) })
}

/// A tool with one shortcut.
@MainActor @Observable
private final class FakeTool: SettingsTool {
    var isEnabled = false
    var tabs: [SettingsToolTab] { [] }
    var shortcuts: [FeatureShortcut] {
        [FeatureShortcut(id: "tool.act", title: "Act", isActive: { self.isEnabled }, action: {})]
    }
    func apply() {}
}
