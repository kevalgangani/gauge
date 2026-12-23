import AppKit
import GaugeCore
import GaugeUI
import Observation
import SwiftUI

@testable import Gauge

/// A module that counts its lifecycle calls, with an id, items and related modules of the test's
/// choice, for tests about modules that show or stand in for each other.
@MainActor
@Observable
class RelatedTestFeature: Feature {
    class var id: FeatureID { "main" }
    class var displayName: LocalizedStringResource { "Main" }
    class var symbolName: String { "circle" }

    @ObservationIgnored let isAvailable: Bool
    /// The items on this Mac now.
    @ObservationIgnored var itemIDs: [String]
    @ObservationIgnored let supportedStyles: [MenuBarStyle]
    @ObservationIgnored let isShownByDefault: Bool
    @ObservationIgnored var startsWhilePaused = false
    var relatedValue: String?
    @ObservationIgnored private(set) var startCount = 0
    @ObservationIgnored private(set) var stopCount = 0
    @ObservationIgnored private(set) var openCount = 0
    @ObservationIgnored private(set) var closeCount = 0

    init(
        itemIDs: [String], isAvailable: Bool = true, isShownByDefault: Bool = true, value: String? = "17%",
        styles: [MenuBarStyle] = [.value, .graph]
    ) {
        self.itemIDs = itemIDs
        self.isAvailable = isAvailable
        self.isShownByDefault = isShownByDefault
        self.relatedValue = value
        self.supportedStyles = styles
    }

    var isRunning: Bool { startCount > stopCount }
    var isDetailOpen: Bool { openCount > closeCount }

    var relatedModules: [RelatedModule] { [] }
    var menuItems: [DropdownMenuItem] { [DropdownMenuItem(id: "open", title: "Open Something") {}] }
    var menuBarItems: [MenuBarItem] {
        itemIDs.map { id in
            MenuBarItem(
                id: id, title: "Item", caption: "Item", symbolName: "circle", tint: .gray,
                defaultEnabled: isShownByDefault, supportedStyles: supportedStyles,
                reading: { MenuBarReading(valueText: "1", fraction: 0.1, warningValue: nil) })
        }
    }
    var historyCharts: [HistoryChartSpec] { [] }
    var detailView: AnyView { AnyView(Color.clear.frame(width: 100, height: 40)) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) { startCount += 1 }
    func stop() { stopCount += 1 }
    func detailDidOpen() { openCount += 1 }
    func detailDidClose() { closeCount += 1 }
}

/// A module whose dropdown has a line of ``SideFeature``, as CPU's has of GPU.
@MainActor
final class MainFeature: RelatedTestFeature {
    override var relatedModules: [RelatedModule] { [RelatedModule(sectionID: "side", featureID: SideFeature.id)] }
}

/// The module the line is about.
@MainActor
final class SideFeature: RelatedTestFeature {
    override static var id: FeatureID { "side" }
    override static var displayName: LocalizedStringResource { "Side" }
    override static var symbolName: String { "gauge.gpu" }
}

/// Opens dropdowns without activating the test host or moving focus.
@MainActor
final class QuietDropdownActivator: DropdownActivating {
    func activateApp() {}
    func makeKey(_ window: NSWindow?) {}
    func returnFocus() {}
}

/// Notes when macOS reports that a popover is on screen, which it does only once its animation has
/// ended, half a second after it opened.
@MainActor
final class PopoverReport: NSObject {
    private(set) var hasShown = false

    init(_ popover: NSPopover) {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(didShow), name: NSPopover.didShowNotification, object: popover)
    }

    @objc private func didShow() {
        hasShown = true
    }
}
