import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HotkeyKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins which shortcuts the sheet lists, and that each row edits the one saved under the name it had
/// in 1.7.0.
@Suite(.serialized) @MainActor struct ShortcutsSheetTests {
    private let bench: AppPageBench

    init() {
        let sound = PageFeature<SoundPageID>()
        sound.shortcuts = [
            FeatureShortcut(id: "sound.nextOutput", title: "Next Sound Output") {},
            FeatureShortcut(id: "sound.micMute", title: "Mic Mute") {},
        ]
        bench = AppPageBench([
            PageFeature<CPUPageID>(), sound, PageFeature<MemoryPageID>(), AbsentPageFeature(),
        ])
    }

    /// The recorders, each with its row's title and the shortcut it shows.
    private func rows() async throws -> [(title: String, keys: String)] {
        let sheet = bench.host(ShortcutsSheet(model: bench.model), width: 480)
        return try await sheet.elements()
            .filter { $0.role == NSAccessibility.Role.textField.rawValue && !$0.label.isEmpty }
            .map { ($0.label, $0.text) }
    }

    /// Modules in the sidebar's order, Combined, then what the modules can do.
    @Test func everyShortcutHasARow() async throws {
        #expect(
            try await rows().map(\.title) == ["cpu", "memory", "sound", "Combined", "Next Sound Output", "Mic Mute"])
    }

    @Test func eachRowShowsTheShortcutSavedUnderItsName() async throws {
        let names = [
            "dropdown.cpu": "cpu", "dropdown.sound": "sound", "dropdown.combined": "Combined",
            "sound.nextOutput": "Next Sound Output", "sound.micMute": "Mic Mute",
        ]
        for (index, name) in names.keys.sorted().enumerated() {
            bench.hotkeyStore.setHotkey(Hotkey(carbonKeyCode: 18 + index, carbonModifiers: 6144), named: name)
        }
        for row in try await rows() {
            let name = names.first { $0.value == row.title }?.key
            #expect(row.keys == name.flatMap(bench.hotkeyStore.hotkey)?.displayText ?? "", "\(row.title)")
        }
    }

    /// It keeps its keys taken, so it has to be there to be cleared.
    @Test func aModuleThisMacDoesNotHaveIsListedWhileItHasAShortcut() async throws {
        bench.hotkeyStore.setHotkey(Hotkey(carbonKeyCode: 11, carbonModifiers: 6144), named: "dropdown.battery")
        #expect(try await rows().map(\.title).prefix(4) == ["cpu", "memory", "Battery", "sound"])
    }

    @Test func theTextsAreThere() async throws {
        let sheet = bench.host(ShortcutsSheet(model: bench.model), width: 480)
        let spoken = try await sheet.elements().map(\.spoken)
        for text in [
            "Keyboard shortcuts", "Press one in any app to open or close that dropdown.", "These work in any app too.",
            "Use at least one of ⌘, ⌃ or ⌥, or a function key.", "Done",
        ] {
            #expect(spoken.contains(text), "\(text)")
        }
    }

    @Test func generalOpensIt() async throws {
        let page = bench.general
        // On no screen, and so the sheet neither.
        page.window.setFrameOrigin(CGPoint(x: -6000, y: 200))
        page.window.orderFrontRegardless()
        try #require(try await page.pageElement("Edit Shortcuts")).press { page.window.attachedSheet != nil }
        let sheet = try #require(page.window.attachedSheet)
        page.window.endSheet(sheet)
    }
}

/// The Battery module on a Mac without a battery.
@MainActor
private final class AbsentPageFeature: Feature {
    static let id: FeatureID = "battery"
    static let displayName: LocalizedStringResource = "Battery"
    static let symbolName = "circle"

    let isAvailable = false
    let menuBarItems: [MenuBarItem] = []
    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
