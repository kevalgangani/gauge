import AppKit
import GaugeUI
import SwiftUI

/// The window of the history. It floats over everything, on every Space and over fullscreen apps, and gets the
/// keyboard while the app in front stays the active one.
final class ClipPanel: NSPanel {
    /// Gets each key before anything in the window or in Gauge's main menu, and says whether it took it.
    var onKey: (NSEvent) -> Bool = { _ in false }

    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isExcludedFromWindowsMenu = true
        // Gauge is hardly ever the active app while it is open.
        allowsToolTipsWhenApplicationIsInactive = true
        // It can be used while Gauge waits for an answer in a panel of its own.
        worksWhenModal = true
        // Nobody sees it. VoiceOver says it.
        title = String(localized: "Clipboard", bundle: .module)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Keys with Command come here first, and only then go to the main menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKey(event) || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey(event) { return }
        super.sendEvent(event)
    }

    /// Whether an input method is writing in the field that is being edited.
    var isComposing: Bool { (firstResponder as? any NSTextInputClient)?.hasMarkedText() == true }

    /// Whether some text is selected in the field that is being edited.
    var hasSelectedText: Bool { ((firstResponder as? NSText)?.selectedRange.length ?? 0) > 0 }
}

/// Stands for what the panel shows, until that is there.
struct PanelPlaceholder: View {
    let model: PanelModel

    @Environment(\.accessibilityReduceTransparency) private var isSolid

    var body: some View { PanelBackground(isSolid: isSolid) }
}
