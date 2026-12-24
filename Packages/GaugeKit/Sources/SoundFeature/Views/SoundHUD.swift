import AppKit
import SwiftUI

/// Shows a notice of Mic Mute, like the volume one macOS shows: low in the middle of the screen with the
/// pointer, gone after a moment. It never takes focus or clicks.
@MainActor
final class SoundHUD {
    /// How long a notice stays before fading.
    static let duration: TimeInterval = 1.3

    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    /// Shows `notice`, replacing any that shows.
    func show(_ notice: MicMuteNotice) {
        let panel = panel ?? Self.makePanel()
        self.panel = panel
        let host = NSHostingView(rootView: MicMuteNoticeView(notice: notice))
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrameOrigin(
                NSPoint(x: frame.midX - host.fittingSize.width / 2, y: frame.minY + frame.height * 0.14))
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.25
                self?.panel?.animator().alphaValue = 0
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration, execute: work)
    }

    /// An empty panel that floats above everything and lets clicks through.
    static func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        return panel
    }
}
