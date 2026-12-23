import GaugeCore
import GaugeUI
import SwiftUI
import Testing

/// Pins which tiles a style grid lists for an item, and which one a saved style selects.
@Suite @MainActor struct StyleChoiceTests {
    private func item(
        _ id: String, styles: [MenuBarStyle] = MenuBarStyle.standard, under parent: String? = nil,
        names: [MenuBarStyle: LocalizedStringResource] = [:], sameDrawing: [MenuBarStyle: MenuBarStyle] = [:]
    ) -> MenuBarItem {
        MenuBarItem(
            id: id, title: "X", caption: "X", symbolName: "cpu", tint: .blue, defaultEnabled: false,
            supportedStyles: styles, presentedUnder: parent, styleNames: names, sameDrawing: sameDrawing,
            reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
    }

    private var memory: MenuBarItem { item("memory") }
    private var memoryItems: [MenuBarItem] {
        [
            memory, item("memory.pages", styles: [.value], under: "memory", names: [.value: "Activity Dots"]),
            item(
                "memory.usedFree", styles: [.value, .labelValue, .bar], under: "memory",
                names: [.value: "Stack", .labelValue: "Stack", .bar: "Two Bars"],
                sameDrawing: [.labelValue: .value]),
        ]
    }
    private var network: MenuBarItem {
        item("network", names: [.value: "Speed"], sameDrawing: [.labelValue: .value])
    }

    @Test func anItemPresentedUnderAnotherIsNotListed() {
        #expect(StyleChoices.listed(memoryItems).map(\.id) == ["memory"])
        #expect(StyleChoices.listed([memory, network]).map(\.id) == ["memory", "network"])
    }

    @Test func anItemsGridEndsWithTheStylesPresentedUnderIt() {
        let choices = StyleChoices.choices(for: memory, among: memoryItems)
        #expect(
            choices.map(\.id) == [
                "memory:value", "memory:labelValue", "memory:graph", "memory:ring", "memory:bar", "memory:histogram",
                "memory.pages:value", "memory.usedFree:value", "memory.usedFree:bar",
            ])
        #expect(
            choices.map { String(localized: $0.name) } == [
                "Symbol & Value", "Label & Value", "Graph", "Ring", "Bar", "Histogram", "Activity Dots", "Stack",
                "Two Bars",
            ])
    }

    @Test func anItemWithoutOthersUnderItListsItsOwnStyles() {
        let items = memoryItems + [network]
        #expect(
            StyleChoices.choices(for: network, among: items).map(\.id) == [
                "network:value", "network:graph", "network:ring", "network:bar", "network:histogram",
            ])
    }

    /// A style is left out only when the grid has the one it looks like.
    @Test func aStyleWhoseLookalikeIsNotOfferedStays() {
        let only = item("x", styles: [.labelValue, .bar], sameDrawing: [.labelValue: .value])
        let choices = StyleChoices.choices(for: only, among: [only])
        #expect(choices.map(\.id) == ["x:labelValue", "x:bar"])
        let selected = StyleChoices.selected(itemID: "x", style: .labelValue, in: choices, items: [only])
        #expect(selected?.id == "x:labelValue")
    }

    /// A saved Label & Value on a pair item still works and selects the tile it looks like.
    @Test func aSavedStyleSelectsTheTileItLooksLike() {
        let items = memoryItems + [network]
        let choices = StyleChoices.choices(for: network, among: items)
        func selected(_ style: MenuBarStyle) -> String? {
            StyleChoices.selected(itemID: "network", style: style, in: choices, items: items)?.id
        }
        #expect(selected(.labelValue) == "network:value")
        #expect(selected(.ring) == "network:ring")
        // An item draws a style it doesn't support in its first one.
        #expect(selected(.stack) == "network:value")
    }

    @Test func anItemPresentedUnderAnotherSelectsItsOwnTile() {
        let choices = StyleChoices.choices(for: memory, among: memoryItems)
        func selected(_ itemID: String, _ style: MenuBarStyle) -> String? {
            StyleChoices.selected(itemID: itemID, style: style, in: choices, items: memoryItems)?.id
        }
        #expect(selected("memory.pages", .value) == "memory.pages:value")
        #expect(selected("memory.usedFree", .labelValue) == "memory.usedFree:value")
        #expect(selected("memory.usedFree", .bar) == "memory.usedFree:bar")
        #expect(selected("unknown", .value) == nil)
    }
}
