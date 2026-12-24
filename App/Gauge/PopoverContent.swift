import GaugeUI
import SwiftUI

/// What a dropdown's popover shows: a module's detail view, or the Combined one, with everything the
/// app provides for it, such as the buttons of its title bar. ⌘, opens Settings and ⌘Q quits.
///
/// The popover is exactly as tall as this view; the detail view caps itself for the screen the
/// popover opens on, read from `visibleHeight`.
struct PopoverContent: View {
    var detail: AnyView
    /// The module's own command, at the left of the title bar.
    var command: DropdownMenuItem?
    /// The way back to the dropdown this one was opened from, before the command; nil for none.
    var back: DropdownMenuItem?
    /// The visible height of the status item's screen, set each time the popover is shown.
    var visibleHeight: CGFloat?
    /// The module's recorded history, for its graphs' range menus; nil while it can't be shown.
    var history: DropdownHistorySource?
    /// Seconds between two samples, set each time the popover is shown.
    var samplingInterval = 2.0
    /// Pause Monitoring, which the title bar names while it is on.
    var pause: MonitoringPause?
    /// Which menu bar items are past their limit; see ``DropdownEnvironment/warnings``.
    var warnings: WarningStates?
    /// How the dropdown shows and opens other modules.
    var related = RelatedModulesAction(summary: { _ in nil }, open: { _ in })
    /// Opens Settings, on the module's page if it has one: the gear in the title bar, and ⌘,.
    var openSettings: @MainActor () -> Void = {}
    /// Which row is open. Closed with the popover, so the dropdown always opens the same way.
    var openRow = DisclosureSelection()
    /// Told the content's height whenever it changes, so the popover can follow it.
    var heightChanged: (@MainActor (CGFloat) -> Void)?
    /// Closes the popover, after the command or for Settings.
    let dismiss: @MainActor () -> Void

    /// A copy of this content with some of it changed.
    func with(_ change: (inout PopoverContent) -> Void) -> PopoverContent {
        var copy = self
        change(&copy)
        return copy
    }

    var body: some View {
        detail
            .frame(width: DropdownContainer<EmptyView, EmptyView>.width)
            // Lay out at the content's own height, not the popover's, and keep it at the top
            // while the popover follows that height (DropdownPopoverController). Laid out
            // at the popover's height mid-animation, a dropdown would switch to scrolling.
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in heightChanged?(height) }
            .frame(maxHeight: .infinity, alignment: .top)
            .environment(\.dropdownVisibleHeight, visibleHeight)
            .environment(\.dropdownCommand, closingCommand)
            .environment(\.dropdownBack, back)
            .environment(\.openModuleSettings, showSettings)
            .environment(\.disclosureSelection, openRow)
            .modifier(
                DropdownEnvironment(
                    command: closingCommand, history: history, samplingInterval: samplingInterval, related: related,
                    isPaused: pause?.isPaused ?? false, warnings: warnings, openSettings: showSettings)
            )
            .background {
                shortcut("q") { NSApp.terminate(nil) }
                shortcut(",", action: showSettings)
            }
    }

    /// The command, closing the dropdown once it has run.
    private var closingCommand: DropdownMenuItem? {
        command.map { command in
            DropdownMenuItem(
                id: command.id, title: command.title, symbolName: command.symbolName, shortcut: command.shortcut
            ) {
                command.action()
                dismiss()
            }
        }
    }

    private func showSettings() {
        openSettings()
        dismiss()
    }

    /// Binds a key, with Command, while the popover is key; invisible and hidden from accessibility.
    private func shortcut(_ key: KeyEquivalent, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Color.clear.frame(width: 0, height: 0)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(key)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}
