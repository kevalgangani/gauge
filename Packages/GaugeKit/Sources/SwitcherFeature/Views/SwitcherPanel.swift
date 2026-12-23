import AppKit
import SwiftUI

/// The switcher's window. It floats over everything, on every Space and over fullscreen apps, and
/// never takes the keyboard from the app in front.
final class SwitcherPanel: NSPanel {
    /// Gets every click on the panel, in the coordinates of ``PanelPlan``. Nothing else does.
    var onClick: ((NSEvent.EventType, _ button: Int, CGPoint) -> Void)?

    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // Above menus, which can be open while the switcher is used.
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        // Gauge is never the active app while its switcher is open.
        allowsToolTipsWhenApplicationIsInactive = true
        // It can be used while Gauge waits for an answer in a panel of its own.
        worksWhenModal = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp:
            let point = event.locationInWindow
            onClick?(event.type, event.buttonNumber, CGPoint(x: point.x, y: frame.height - point.y))
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: break
        default: super.sendEvent(event)
        }
    }
}

/// A title that is cut short, and where it can be pointed at to read it in full.
struct ToolTip: Equatable {
    let title: String
    let frame: CGRect
}

/// Holds the panel's views and follows the pointer over them.
final class SwitcherPanelContent: NSView {
    /// Called when the pointer moved, with where it is on the screen.
    var onMove: (() -> Void)?
    private(set) var toolTips: [ToolTip] = []
    private var titles: [NSString] = []

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        // Always, since neither the panel nor Gauge is active.
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
                owner: self))
    }

    override func mouseMoved(with event: NSEvent) { onMove?() }
    override func mouseExited(with event: NSEvent) { onMove?() }

    /// Shows each title in full while the pointer rests on its frame.
    func setToolTips(_ tips: [ToolTip]) {
        toolTips = tips
        removeAllToolTips()
        // AppKit doesn't keep the texts itself.
        titles = tips.map { $0.title as NSString }
        for (title, tip) in zip(titles, tips) { addToolTip(tip.frame, owner: title, userData: nil) }
    }
}
