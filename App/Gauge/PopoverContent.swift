import GaugeUI
import SwiftUI

/// A feature's dropdown: its detail view, a hairline separator, then menu items like an
/// `NSMenu` — the feature's own items followed by "Pause Monitoring" (or "Resume
/// Monitoring") and "Gauge Settings" (⌘,). ⌘Q quits.
///
/// The popover is exactly as tall as this view; the detail view caps itself for the screen
/// the popover opens on, read from `visibleHeight`, leaving room for the menu items, whose
/// count (the feature's plus the app's) it reads from `dropdownMenuItemCount`.
struct PopoverContent: View {
    var detail: AnyView
    var menuItems: [DropdownMenuItem]
    /// The visible height of the status item's screen, set each time the popover is shown.
    var visibleHeight: CGFloat?
    /// The module's recorded history, for its graphs' range menus; nil while it can't be shown.
    var history: DropdownHistorySource?
    /// Seconds between two samples, set each time the popover is shown.
    var samplingInterval = 2.0
    /// Pause Monitoring; nil leaves its menu item out.
    var pause: MonitoringPause?
    /// Told the content's height whenever it changes, so the popover can follow it.
    var heightChanged: (@MainActor (CGFloat) -> Void)?
    /// Closes the popover after a menu item's action runs.
    let dismiss: @MainActor () -> Void

    @Environment(\.openSettings) private var openSettings

    /// Space between the separator and the first menu item.
    private static let separatorBottomPadding: CGFloat = 5
    /// Space below the last menu item, like the inset at the end of an `NSMenu`.
    private static let bottomPadding: CGFloat = 5

    /// A copy of this content with some of it changed.
    func with(_ change: (inout PopoverContent) -> Void) -> PopoverContent {
        var copy = self
        change(&copy)
        return copy
    }

    var body: some View {
        VStack(spacing: 0) {
            detail
            Divider()
                .padding(.horizontal, 14)
                .padding(.bottom, Self.separatorBottomPadding)
            ForEach(menuItems + appItems) { item in
                MenuItemRow(item: item, dismiss: dismiss)
            }
        }
        .padding(.bottom, Self.bottomPadding)
        .frame(width: DropdownContainer<EmptyView, EmptyView>.width)
        // Lay out at the content's own height, not the popover's, and keep it at the top
        // while the popover follows that height (DropdownPopoverController). Laid out
        // at the popover's height mid-animation, a dropdown would switch to scrolling.
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in heightChanged?(height) }
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.dropdownVisibleHeight, visibleHeight)
        .environment(\.dropdownMenuItemCount, menuItems.count + appItems.count)
        .environment(\.isMonitoringPaused, pause?.isPaused ?? false)
        .environment(\.historySource, history)
        .environment(\.samplingInterval, samplingInterval)
        .background { quitShortcut }
    }

    /// The app's own items, after the feature's: Pause or Resume Monitoring, then Settings.
    private var appItems: [DropdownMenuItem] {
        (pause.map { [Self.pauseItem($0)] } ?? []) + [settingsItem]
    }

    /// "Pause Monitoring" while monitoring, "Resume Monitoring" while paused.
    static func pauseItem(_ pause: MonitoringPause) -> DropdownMenuItem {
        DropdownMenuItem(
            id: "app.pause", title: pause.isPaused ? "Resume Monitoring" : "Pause Monitoring"
        ) {
            pause.toggle()
        }
    }

    /// The Settings item, last.
    private var settingsItem: DropdownMenuItem {
        let openSettings = openSettings
        return DropdownMenuItem(
            id: "app.settings", title: "Gauge Settings", shortcut: KeyboardShortcut(",", modifiers: .command)
        ) {
            SettingsActivation.open(with: openSettings)
        }
    }

    /// Binds ⌘Q while the popover is key; invisible and hidden from accessibility.
    private var quitShortcut: some View {
        Button {
            NSApp.terminate(nil)
        } label: {
            Color.clear
                .frame(width: 0, height: 0)
        }
        .buttonStyle(.plain)
        .keyboardShortcut("q")
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}
