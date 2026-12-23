import AppKit
import GaugeUI
import SwiftUI

/// Lets the scroll wheel or a trackpad move a slider while the pointer is over it.
///
/// - A mouse wheel notch moves it 5% of its range; on a trackpad, 200 points of finger travel
///   cover the whole range.
/// - Up raises it, whichever way the Mac scrolls content.
/// - A trackpad swipe belongs to the slider only if it started over it, so a list scrolling
///   under the pointer keeps scrolling; the momentum after a swipe that moved the slider is
///   swallowed, so it doesn't fling the list.
/// - In a picture of the dropdown (`\.isPicture`) it does nothing.
struct SliderScrolling: ViewModifier {
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// Called after each change, as when a drag ends.
    let onChange: () -> Void

    @State private var monitor = ScrollMonitor()
    @Environment(\.isPicture) private var isPicture

    func body(content: Content) -> some View {
        content
            .background {
                if !isPicture {
                    HoverTracker { hovering, _ in
                        if hovering { monitor.start(adjust) } else { monitor.stopWhenIdle() }
                    }
                }
            }
            .onDisappear { monitor.stop() }
    }

    private func adjust(_ fraction: Double) {
        let span = range.upperBound - range.lowerBound
        let next = min(max(value + fraction * span, range.lowerBound), range.upperBound)
        guard next != value else { return }
        value = next
        onChange()
    }
}

/// The scroll events a slider claims, from a local event monitor installed while the pointer is
/// over it.
@MainActor
final class ScrollMonitor {
    /// What a wheel notch moves, as a fraction of the range.
    static let notch = 0.05
    /// The trackpad travel, in points, that covers the whole range.
    static let fullSwipe = 200.0

    private var monitor: Any?
    private var isHovering = false
    private var claimsSwipe = false

    func start(_ adjust: @escaping @MainActor (Double) -> Void) {
        isHovering = true
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let scroll = Scroll(event)
            let claimed = MainActor.assumeIsolated { self?.claims(scroll, adjust) ?? false }
            return claimed ? nil : event
        }
    }

    /// The pointer left: stop at once, unless a swipe it claimed is still running.
    func stopWhenIdle() {
        isHovering = false
        if !claimsSwipe { stop() }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        claimsSwipe = false
    }

    /// What the monitor needs of a scroll event, read on the spot.
    private struct Scroll: Sendable {
        /// How far it moves upward, whichever way the Mac scrolls content.
        let upward: Double
        let isPrecise: Bool
        let phase: NSEvent.Phase
        let momentumPhase: NSEvent.Phase

        init(_ event: NSEvent) {
            upward = event.scrollingDeltaY * (event.isDirectionInvertedFromDevice ? -1 : 1)
            isPrecise = event.hasPreciseScrollingDeltas
            phase = event.phase
            momentumPhase = event.momentumPhase
        }
    }

    /// Whether the slider takes `scroll`, moving it if so.
    private func claims(_ scroll: Scroll, _ adjust: @MainActor (Double) -> Void) -> Bool {
        guard scroll.isPrecise else {
            guard isHovering, scroll.upward != 0 else { return false }
            adjust(scroll.upward > 0 ? Self.notch : -Self.notch)
            return true
        }
        if scroll.phase == .began { claimsSwipe = isHovering }
        if !scroll.momentumPhase.isEmpty {
            let claimed = claimsSwipe
            if scroll.momentumPhase == .ended || scroll.momentumPhase == .cancelled { finishSwipe() }
            return claimed
        }
        guard claimsSwipe else {
            if !isHovering { stop() }
            return false
        }
        // The claim outlasts the swipe's end, so the momentum after it is swallowed too.
        adjust(scroll.upward / Self.fullSwipe)
        return true
    }

    private func finishSwipe() {
        claimsSwipe = false
        if !isHovering { stop() }
    }
}
