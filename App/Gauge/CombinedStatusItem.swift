import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

/// The Combined item's status item and its dropdown popover. ``StatusBarController`` creates
/// it while the Combined item is shown and drives it (`StatusBarController+Combined`).
@MainActor
final class CombinedStatusItem: NSObject, NSPopoverDelegate {
    let statusItem: NSStatusItem
    let hostingView: StatusItemHostingView
    let popover: DropdownPopover
    let popoverContent: DropdownPopoverController
    /// The features of the open dropdown that were told what of them is on screen.
    let lifecycle = CombinedDropdownLifecycle()
    /// Which module's block is open. Kept while a module's own dropdown takes the place of the blocks, so
    /// the way back leads to where it was opened.
    let openBlock = DisclosureSelection()
    /// What the label draws now: each reading's id and options. The label is rebuilt only
    /// when this changes; the readings themselves update live.
    var signature: [CombinedSignature] = []
    /// How many times the label was rebuilt since the item was created; for tests.
    var labelRebuilds = 0
    /// The visible height of the screen the dropdown last opened on.
    var visibleHeight: CGFloat?
    /// Called once the popover is on screen, and once it closed.
    var didShow: (@MainActor () -> Void)?
    var didClose: (@MainActor () -> Void)?

    init(statusItem: NSStatusItem, hostingView: StatusItemHostingView, emptyContent: PopoverContent) {
        self.statusItem = statusItem
        self.hostingView = hostingView
        let popover = DropdownPopover()
        self.popover = popover
        self.popoverContent = DropdownPopoverController(
            content: NSHostingController(rootView: emptyContent), popover: popover)
        super.init()
        popover.delegate = self
    }

    func popoverDidShow(_ notification: Notification) {
        didShow?()
    }

    func popoverDidClose(_ notification: Notification) {
        didClose?()
    }

    /// Closes the dropdown (telling its features) and takes the item out of the menu bar.
    func remove() {
        if popover.isShown {
            popover.delegate = nil
            popover.close()
        }
        // Also when the popover is already off screen: macOS may not have reported the close yet.
        lifecycle.close()
        hostingView.removeFromSuperview()
        NSStatusBar.system.removeStatusItem(statusItem)
    }
}

/// One reading of the Combined label as drawn: its id and options.
struct CombinedSignature: Equatable {
    let id: String
    let options: MenuBarOptions
}
