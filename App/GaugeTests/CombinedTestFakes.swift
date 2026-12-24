import AppKit
import GaugeCore
import GaugeUI
import HotkeyKit
import SwiftUI

@testable import Gauge

// Fakes shared by the Combined item's tests.

protocol CombinedTestID {
    static var id: FeatureID { get }
}

enum AlphaID: CombinedTestID {
    static let id: FeatureID = "alpha"
}

enum BetaID: CombinedTestID {
    static let id: FeatureID = "beta"
}

/// A module counting its lifecycle calls; its items are off by default except the first.
@MainActor
final class CombinedTestFeature<ID: CombinedTestID>: Feature {
    static var id: FeatureID { ID.id }
    static var displayName: LocalizedStringResource { LocalizedStringResource(stringLiteral: ID.id.rawValue) }
    static var symbolName: String { "circle" }

    var itemIDs: [String]
    /// The items Settings shows as styles of another one, by id.
    var presentedUnder: [String: String] = [:]
    var dropdownCustomization: DropdownCustomization?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    var isRunning: Bool { startCount > stopCount }
    private(set) var openCount = 0
    private(set) var closeCount = 0
    /// How often its summary was opened and closed, in the Combined dropdown.
    private(set) var summaryOpenCount = 0
    private(set) var summaryCloseCount = 0
    /// Whether its summary and its whole dropdown are on screen, as far as it was told.
    var isSummaryOpen: Bool { summaryOpenCount > summaryCloseCount }
    var isDetailOpen: Bool { openCount > closeCount }

    init(itemIDs: [String]) {
        self.itemIDs = itemIDs
    }

    let isAvailable = true
    var isPresent = true
    var menuBarItems: [MenuBarItem] {
        itemIDs.map { id in
            MenuBarItem(
                id: id, title: LocalizedStringResource(stringLiteral: id), caption: "Item", symbolName: "circle",
                tint: .gray, defaultEnabled: true,
                supportedStyles: [.value, .graph], presentedUnder: presentedUnder[id],
                isPresent: isPresent, reading: { MenuBarReading(valueText: "1", fraction: 0.1, warningValue: nil) })
        }
    }
    var detailView: AnyView {
        AnyView(
            DropdownContainer {
                DropdownHeader(title: Self.displayName)
            } content: {
                Tile(title: nil) { Text(verbatim: "All of \(ID.id.rawValue)") }
                ForEach(relatedModules, id: \.featureID.rawValue) { RelatedModuleRow($0.featureID) }
            })
    }
    var combinedSummary: AnyView { AnyView(Text(verbatim: "Summary of \(ID.id.rawValue)")) }
    /// What its open block shows; nil for a module that has nothing to add.
    var detail: String?
    var combinedDetail: AnyView? { detail.map { AnyView(Text(verbatim: $0)) } }
    /// What other modules' lines about it say.
    var relatedValue: String?
    /// The modules its dropdown has a line of.
    var relatedModules: [RelatedModule] = []
    func summaryDidOpen() { summaryOpenCount += 1 }
    func summaryDidClose() { summaryCloseCount += 1 }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) { startCount += 1 }
    func stop() { stopCount += 1 }
    func detailDidOpen() { openCount += 1 }
    func detailDidClose() { closeCount += 1 }
}

/// Keeps hotkeys in memory.
@MainActor
final class MemoryHotkeyStore: HotkeyStoring {
    private var hotkeys: [String: Hotkey] = [:]
    func hotkey(named name: String) -> Hotkey? { hotkeys[name] }
    func setHotkey(_ hotkey: Hotkey?, named name: String) { hotkeys[name] = hotkey }
}

/// Opens dropdowns without activating the test host or moving focus.
@MainActor
final class CombinedQuietActivator: DropdownActivating {
    func activateApp() {}
    func makeKey(_ window: NSWindow?) {}
    func returnFocus() {}
}

// MARK: - Finding AppKit's controls

extension NSView {
    /// The first table or list, this view or below it.
    var firstTable: NSTableView? { self as? NSTableView ?? subviews.lazy.compactMap(\.firstTable).first }

    /// The first colour well below this view.
    var firstColorWell: NSColorWell? {
        for view in subviews {
            if let well = view as? NSColorWell ?? view.firstColorWell { return well }
        }
        return nil
    }
}

extension NSColorWell {
    /// What macOS does when a swatch is clicked.
    func pick(_ color: NSColor) {
        self.color = color
        sendAction(action, to: target)
    }
}
