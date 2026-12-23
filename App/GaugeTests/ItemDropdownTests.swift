import AppKit
import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins that each menu bar item opens its own dropdown, for a feature (like Sensors) whose items
/// have different ones.
@MainActor
@Suite(.serialized)
final class ItemDropdownTests {
    private let defaults: UserDefaults
    private let settings: SettingsStore

    init() {
        defaults = UserDefaults(suiteName: Self.suiteName) ?? .standard
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.ItemDropdownTests"

    /// Each status item's popover is built from its own item's dropdown.
    @Test func eachStatusItemBuildsItsOwnItemsDropdown() {
        let feature = TwoItemFeature()
        let controller = StatusBarController(features: [feature], settings: settings, sampler: Sampler())
        controller.reload()
        #expect(Set(feature.detailRequests) == ["left", "right"])
        #expect(feature.detailRequests.count == 2)
        controller.reload()
        // Nothing changed, so no popover is rebuilt.
        #expect(feature.detailRequests.count == 2)
        settings.setEnabled(false, itemID: "left")
        settings.setEnabled(false, itemID: "right")
        controller.reload()
    }
}

/// A feature with a "left" and a "right" item, recording which item each dropdown is built for.
@MainActor
private final class TwoItemFeature: Feature {
    static let id: FeatureID = "twoItems"
    static let displayName: LocalizedStringResource = "Two Items"
    static let symbolName = "circle"

    let isAvailable = true

    /// The item ids `detailView(for:)` was asked for, in order.
    private(set) var detailRequests: [String] = []

    func detailView(for itemID: String) -> AnyView {
        detailRequests.append(itemID)
        return detailView
    }

    var menuBarItems: [MenuBarItem] {
        ["left", "right"].map { id in
            MenuBarItem(
                id: id, title: "Item", caption: "Item", symbolName: Self.symbolName, tint: .gray,
                defaultEnabled: true,
                reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        }
    }

    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}
