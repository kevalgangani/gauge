import AppKit
import Foundation
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins where a module's own rows go among the app's, and what the controls on its tabs do.
@MainActor
@Suite(.showsNothing, .serialized)
final class ModuleTabContentTests: ModulePageTests {
    // MARK: - Rows in the app's own groups

    /// As on Clock's board: the module's groups come first, and its rows are the first in Contents.
    @Test func onTheDropdownTabTheModulesOwnComesFirst() throws {
        let feature = PageFeature<AlphaID>()
        feature.dropdownCustomization = customization(wells: [
            DropdownColorWell(id: "user", title: "User", defaultColor: .blue)
        ])
        feature.rows[.dropdown] = "Look"
        feature.groupRows[.dropdownContents] = "Top processes"
        let texts = try texts(on: .dropdown, of: makeModel([feature]))
        let places = ["Look", "Sections", "Contents", "Top processes", "Colours"].map { texts.firstIndex(of: $0) }
        #expect(places.allSatisfy { $0 != nil })
        #expect(places.compactMap(\.self) == places.compactMap(\.self).sorted())
    }

    /// Without colours or app shortcuts the rows still have their group.
    @Test func rowsAloneMakeTheContentsGroup() throws {
        let feature = PageFeature<AlphaID>()
        feature.dropdownCustomization = customization()
        #expect(try !texts(on: .dropdown, of: makeModel([feature])).contains("Contents"))
        feature.groupRows[.dropdownContents] = "Top processes"
        #expect(try texts(on: .dropdown, of: makeModel([feature])).contains("Contents"))
    }

    /// A row of one item is among the options of that item only, also while it is drawn as a style
    /// that is an item of its own.
    @Test func anItemsRowsAreAmongItsOptions() throws {
        let feature = PageFeature<AlphaID>()
        feature.itemIDs = ["one", "two", "one.pair"]
        feature.presentedUnder = ["one.pair": "one"]
        feature.hiddenItemIDs = ["one.pair"]
        feature.groupRows[.itemOptions(itemID: "one")] = "Count inactive memory as free"
        let model = makeModel([feature])
        let hasRow = { try self.texts(on: .menuBar, of: model).contains("Count inactive memory as free") }
        #expect(try hasRow())
        model.setChoice(StyleChoice(itemID: "one.pair", style: .value, name: "Pair"), instanceID: "one")
        #expect(try hasRow())
        // The first row is selected, now the other item.
        model.moveInstance("two", to: 0, in: model.modules[0])
        #expect(try !hasRow())
    }

    /// Somebody who reads Memory only in Combined still chooses what counts as free.
    @Test func withoutTheItemItsRowsAreAGroupOfTheirOwn() throws {
        let feature = PageFeature<AlphaID>()
        feature.hiddenItemIDs = ["one"]
        feature.groupRows[.itemOptions(itemID: "one")] = "Count inactive memory as free"
        let model = makeModel([feature])
        let without = try texts(on: .menuBar, of: model)
        #expect(without.contains("Nothing here is in the menu bar."))
        #expect(without.contains("one") && !without.contains("Options for one"))
        #expect(without.filter { $0 == "Count inactive memory as free" }.count == 1)
        // In the menu bar they are among its options, and only there.
        model.addItem(try #require(model.entry(id: "one")).item, in: model.modules[0])
        let with = try texts(on: .menuBar, of: model)
        #expect(with.contains("Options for one"))
        #expect(with.filter { $0 == "Count inactive memory as free" }.count == 1)
    }

    /// Each item that isn't in the menu bar has its own group, and one without rows has none.
    @Test func eachOfSeveralItemsKeepsItsRows() throws {
        let feature = PageFeature<AlphaID>()
        feature.itemIDs = ["one", "two", "three", "one.pair"]
        feature.presentedUnder = ["one.pair": "one"]
        feature.hiddenItemIDs = ["one", "two", "three", "one.pair"]
        feature.groupRows[.itemOptions(itemID: "one")] = "Row of one"
        feature.groupRows[.itemOptions(itemID: "two")] = "Row of two"
        let model = makeModel([feature])
        let none = try texts(on: .menuBar, of: model)
        #expect(
            none.filter { ["one", "Row of one", "two", "Row of two", "three"].contains($0) }
                == ["one", "Row of one", "two", "Row of two"])
        // Drawn as the style that is an item of its own, "one" is in the menu bar.
        model.setEnabled(true, try #require(model.entry(id: "one.pair")).item)
        let one = try texts(on: .menuBar, of: model)
        #expect(one.contains("Options for one") && !one.contains("Options for two"))
        #expect(one.filter { $0.hasPrefix("Row of") } == ["Row of one", "Row of two"])
    }

    /// Sound's "It moves between" below Next Sound Output, and nothing of it below Mic Mute.
    @Test func aShortcutsRowsAreBelowIt() throws {
        let feature = PageFeature<AlphaID>()
        feature.shortcuts = [
            FeatureShortcut(id: "next", title: "Next Sound Output") {},
            FeatureShortcut(id: "mute", title: "Mic Mute") {},
        ]
        feature.groupRows[.shortcut(id: "next")] = "It moves between"
        feature.rows[.options] = "Volume"
        let texts = try texts(on: .options, of: makeModel([feature]))
        let expected = ["Volume", "Shortcuts", "Next Sound Output", "It moves between", "Mic Mute"]
        #expect(texts.filter(expected.contains).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } == expected)
    }

    /// The page asserts it in debug builds, for whoever builds a module.
    @Test func rowsForAShortcutThereIsntAreNoticed() {
        let feature = PageFeature<AlphaID>()
        #expect(OptionsTab.answersOnlyForItsShortcuts(feature))
        feature.shortcuts = [FeatureShortcut(id: "next", title: "Next Sound Output") {}]
        feature.groupRows[.shortcut(id: "next")] = "It moves between"
        #expect(OptionsTab.answersOnlyForItsShortcuts(feature))
        feature.anyShortcutsRow = "It moves between"
        #expect(!OptionsTab.answersOnlyForItsShortcuts(feature))
    }

    /// Clock's "Choose cities and time zones in Options."
    @Test func theNoteOfASectionLinksToAnotherTab() async throws {
        let feature = PageFeature<AlphaID>()
        feature.dropdownCustomization = DropdownCustomization(
            featureID: AlphaID.id,
            sections: [
                DropdownSection(id: "graph", title: "Graph"),
                DropdownSection(id: "cities", title: "Cities", note: "Choose cities in [Options](tab:options)."),
            ], colorWells: [], settings: settings, present: { [] })
        feature.rows[.options] = "Options row"
        let model = makeModel([feature])
        let module = model.modules[0]
        try await ActiveApp.pretending {
            let window = self.page(.dropdown, of: model)
            defer { window.close() }
            let page = AccessibilityElement(of: window)
            let note = try #require(page.all.first { $0.text == "Choose cities in Options." })
            // By VoiceOver, then with a click.
            #expect(note.perform("Options"))
            #expect(model.openTab(of: module) == .options)
            model.destination = .module(module.id, .dropdown)
            try await ActiveApp.bringToFront(window)
            let link = window.convertFromScreen(try #require(page.first(.link, label: "Options")).frame)
            try await ActiveApp.click(CGPoint(x: link.midX, y: link.midY), in: window) {
                model.openTab(of: module) == .options
            }
            #expect(model.openTab(of: module) == .options)
        }
    }

    // MARK: - What the tabs change

    @Test func theAlertsTabSavesEachPartOfALimit() throws {
        let feature = PageFeature<AlphaID>()
        feature.rules = ["one": Self.rule]
        let model = makeModel([feature])
        try onPage(.alerts, of: model) { view in
            let page = AccessibilityElement(of: view)
            let switches = page.all.filter { $0.role == NSAccessibility.Role.checkBox.rawValue }
            try #require(switches.count == 2)
            switches[0].press()
            #expect(!settings.warningEnabled(itemID: "one", default: true))
            #expect(!settings.alertEnabled(itemID: "one"))
            switches[1].press()
            #expect(settings.alertEnabled(itemID: "one"))
            try #require(page.first(.slider, label: "Limit")).increment()
            #expect(settings.warningThreshold(itemID: "one", rule: Self.rule) > 0.9)
        }
    }

    /// As on the boards, and in 1.7.0.
    @Test func theNamesOfHiddenSectionsAreGrey() throws {
        // Dark text on light, whatever the Mac uses now. Set on the window only, the views would keep
        // the colours they were made with.
        NSApp.appearance = NSAppearance(named: .aqua)
        defer { NSApp.appearance = nil }
        let feature = PageFeature<AlphaID>()
        let customization = customization()
        feature.dropdownCustomization = customization
        let model = makeModel([feature])
        let shown = try darkestPoint(ofSectionRow: 0, model)
        customization.setShown(false, sectionID: "graph")
        #expect(try darkestPoint(ofSectionRow: 0, model) > shown + 0.2)
        #expect(try abs(darkestPoint(ofSectionRow: 1, model) - shown) < 0.05)
    }

    /// The brightness of the darkest point of a section's name on the Dropdown tab, 0 for black.
    private func darkestPoint(ofSectionRow row: Int, _ model: SettingsModel) throws -> Double {
        try onPage(.dropdown, of: model) { view in
            let switches = AccessibilityElement(of: view).all.filter {
                $0.role == NSAccessibility.Role.checkBox.rawValue
            }
            let window = try #require(view.window)
            view.layoutSubtreeIfNeeded()
            let middle = window.convertFromScreen(try #require(switches.dropFirst(row).first).frame).midY
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let scale = Double(image.pixelsWide) / view.bounds.width
            var darkest = 1.0
            // The name, between the handle and the switch.
            for column in 60..<130 {
                for line in -8..<8 {
                    let color = image.colorAt(
                        x: Int(Double(column) * scale), y: Int((view.bounds.height - middle + Double(line)) * scale))
                    darkest = min(darkest, Double(color?.usingColorSpace(.sRGB)?.brightnessComponent ?? 1))
                }
            }
            return darkest
        }
    }

    /// The toolbar asks which tabs there are. Asking the module for its rows then, with live readings
    /// on them, would redraw the whole window at each reading.
    @Test func askingForTheTabsReadsNothingOfTheModule() {
        let feature = PageFeature<AlphaID>()
        let live = LiveRows()
        feature.makeOptions = { live.reading > 0 ? AnyView(Text(verbatim: "Row")) : nil }
        let model = makeModel([feature])
        let module = model.modules[0]
        nonisolated(unsafe) var isRedrawn = false
        withObservationTracking {
            #expect(model.tabs(of: module) == [.menuBar, .options])
            #expect(model.openTab(of: module) == .menuBar)
        } onChange: {
            isRedrawn = true
        }
        live.reading += 1
        #expect(!isRedrawn)
    }
}

/// Something a module's rows show that changes all the time.
@MainActor @Observable
private final class LiveRows {
    var reading = 1
}
