import GaugeUI
import SwiftUI

/// What the app provides for a module's dropdown: the buttons of its title bar, the history of its
/// graphs, other modules' values, and whether monitoring is paused. The same in the popover and in
/// the preview in Settings.
struct DropdownEnvironment: ViewModifier {
    /// The module's own command, at the left of the title bar.
    var command: DropdownMenuItem?
    /// The module's recorded history, for its graphs' range menus; nil while it can't be shown.
    var history: DropdownHistorySource?
    /// Seconds between two samples.
    var samplingInterval: Double
    /// How the dropdown shows and opens other modules.
    var related: RelatedModulesAction
    var isPaused: Bool
    /// Which menu bar items are past their limit, so a dropdown warns exactly when its item does.
    var warnings: WarningStates?
    /// What the gear in the title bar does.
    var openSettings: @MainActor () -> Void

    func body(content: Content) -> some View {
        content
            .environment(\.dropdownCommand, command)
            .environment(\.openModuleSettings, openSettings)
            .environment(\.relatedModules, related)
            .environment(\.isMonitoringPaused, isPaused)
            .environment(\.warningStates, warnings)
            .environment(\.historySource, history)
            .environment(\.samplingInterval, samplingInterval)
    }
}

extension DropdownEnvironment {
    /// For a picture of `feature`'s dropdown: it looks the same, but its buttons and their shortcuts
    /// do nothing. While nobody `isLooking` it has no recorded history: a graph reads that every minute
    /// for as long as it has it.
    @MainActor static func picture(
        of feature: any Feature, in controller: StatusBarController, isLooking: Bool
    ) -> Self {
        DropdownEnvironment(
            command: feature.menuItems.first.map {
                DropdownMenuItem(id: $0.id, title: $0.title, symbolName: $0.symbolName) {}
            },
            history: isLooking ? controller.historySource(for: feature) : nil,
            samplingInterval: controller.samplingInterval,
            related: RelatedModulesAction(
                summary: { [weak controller] in controller?.relatedSummary(of: $0) }, open: { _ in }),
            isPaused: controller.pause.isPaused, warnings: controller.warnings, openSettings: {})
    }
}
