import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// The list behind Add Item.
@MainActor
@Suite(.serialized)
struct AddItemPopoverTests {
    private func item(
        _ number: Int, isPresent: Bool = true, absentText: LocalizedStringResource? = nil,
        absentHelp: LocalizedStringResource? = nil
    ) -> MenuBarItem {
        MenuBarItem(
            id: "made.up.\(number)", title: .verbatim("Item \(number)"), caption: .verbatim("Item"),
            symbolName: "circle", tint: .gray, defaultEnabled: false, isPresent: isPresent, absentText: absentText,
            absentHelp: absentHelp,
            reading: { MenuBarReading(valueText: "\(number)%", fraction: nil, warningValue: nil) })
    }

    private func view(_ items: [MenuBarItem]) -> HostedView {
        let popover = AddItemPopover(items: items, isShown: { _ in false }, canAdd: { _ in true }, add: { _ in })
        return HostedView(popover, width: 340)
    }

    @Test func somethingThatIsAwaySaysSo() async throws {
        let found = try await view([item(1), item(2, isPresent: false)]).elements()
        #expect(found.contains { $0.spoken.contains("Item 2") && $0.spoken.contains("Not connected") })
        #expect(!found.contains { $0.spoken.contains("Item 1") && $0.spoken.contains("Not connected") })
    }

    @Test(arguments: [3, 40])
    func aLongListScrolls(count: Int) async throws {
        let hosted = view((1...count).map { item($0) })
        try await hosted.resizeToFit()
        let found = try await hosted.elements()
        #expect(found.contains { $0.role == NSAccessibility.Role.scrollArea.rawValue } == (count > 14))
        #expect(hosted.window.frame.height < 500, "\(hosted.window.frame.height)")
    }

    @Test func anItemSaysInItsOwnWordsWhyItIsAway() async throws {
        let off = item(3, isPresent: false, absentText: "Turn on the thing")
        let found = try await view([off]).elements()
        #expect(found.contains { $0.spoken.contains("Turn on the thing") }, "\(found.map(\.spoken))")
        #expect(!found.contains { $0.spoken.contains("Not connected") })
    }

    /// Such as a disk that hasn't been read for a while.
    @Test func somethingWithoutAValueShowsADash() async throws {
        let unread = MenuBarItem(
            id: "made.up.unread", title: .verbatim("Unread"), caption: .verbatim("Unread"), symbolName: "circle",
            tint: .gray, defaultEnabled: false,
            reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        let found = try await view([unread]).elements()
        #expect(found.contains { $0.spoken.contains("—") }, "\(found.map(\.spoken))")
    }

    @Test func anItemThatIsAwaySaysWhatToDoInItsHelpTag() async throws {
        let off = item(4, isPresent: false, absentText: "Option is off", absentHelp: "Turn on the option")
        let found = try await view([off]).elements()
        #expect(found.contains { $0.help == "Turn on the option" }, "\(found.map(\.help))")
    }
}
