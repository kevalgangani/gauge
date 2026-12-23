import AppKit
import SwiftUI

/// Reports when the pointer enters or leaves the view, even while Gauge isn't the active
/// app. The dropdown can be open while another app stays frontmost, and SwiftUI's
/// `onHover` then reports nothing.
///
/// In a picture (`\.isPicture`) it reports nothing.
public struct HoverTracker: NSViewRepresentable {
    /// Called with `true` on enter and `false` on exit, and the tracking view, which
    /// covers the tracked area (for placing something beside it).
    let onChange: @MainActor (Bool, NSView) -> Void

    /// Creates a tracker that calls `onChange` on enter and exit.
    public init(onChange: @escaping @MainActor (Bool, NSView) -> Void) {
        self.onChange = onChange
    }

    public func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView(onChange: onChange)
        view.isTracking = !context.environment.isPicture
        return view
    }

    public func updateNSView(_ view: TrackingView, context: Context) {
        view.onChange = onChange
        view.isTracking = !context.environment.isPicture
    }

    /// A view that only tracks the pointer; clicks pass through to the views above it.
    public final class TrackingView: NSView {
        var onChange: @MainActor (Bool, NSView) -> Void
        /// Whether it reports the pointer.
        var isTracking = true {
            didSet { if isTracking != oldValue { updateTrackingAreas() } }
        }

        init(onChange: @escaping @MainActor (Bool, NSView) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        override public func updateTrackingAreas() {
            super.updateTrackingAreas()
            for area in trackingAreas {
                removeTrackingArea(area)
            }
            guard isTracking else { return }
            addTrackingArea(
                NSTrackingArea(
                    rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }

        override public func mouseEntered(with event: NSEvent) { onChange(true, self) }

        override public func mouseExited(with event: NSEvent) { onChange(false, self) }

        override public func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
