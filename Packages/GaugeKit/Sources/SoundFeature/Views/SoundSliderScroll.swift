import AppKit
import GaugeUI
import SwiftUI

/// Lets the scroll wheel or a trackpad move a slider while the pointer is over it.
///
/// - A mouse wheel notch moves it 5% of its range; on a trackpad, 200 points of finger travel
///   cover the whole range. Each starts from where the volume is at that moment.
/// - Up raises it, whichever way the Mac scrolls content.
/// - A scroll that began elsewhere never moves it (``SliderScrolls``).
/// - Disabled, or in a picture of the dropdown (`\.isPicture`), it leaves the wheel alone.
struct SliderScrolling: ViewModifier {
    /// The value, read anew for every step.
    @Binding var value: Double
    let range: ClosedRange<Double>

    @State private var target = SliderScrolls.Target()
    @State private var own = SliderScrolls()
    @Environment(\.sliderScrolls) private var shared
    @Environment(\.isPicture) private var isPicture
    @Environment(\.isEnabled) private var isEnabled

    private var scrolls: SliderScrolls { shared ?? own }

    func body(content: Content) -> some View {
        if isPicture {
            content
        } else {
            content
                .background {
                    HoverTracker { isHovering, view in
                        target.move = move
                        target.window = view.window
                        if isHovering { scrolls.pointerEntered(target) } else { scrolls.pointerLeft(target) }
                    }
                }
                .onChange(of: isEnabled, initial: true) { target.isEnabled = isEnabled }
                .onAppear { scrolls.add(target) }
                .onDisappear { scrolls.remove(target) }
        }
    }

    /// Moves the value by `fraction` of the range. What the slider holds back of a slow swipe, such as
    /// at 100%, counts for the next step.
    private func move(_ fraction: Double) {
        let now = value
        let way = fraction * (range.upperBound - range.lowerBound) + target.heldBack
        let next = min(max(now + way, range.lowerBound), range.upperBound)
        target.heldBack = 0
        guard next != now else { return }
        value = next
        let missing = next - value
        // More than that is no holding back: somebody else changes the volume, or the device won't.
        if abs(missing) < SoundSlider.hold { target.heldBack = missing }
    }
}

extension EnvironmentValues {
    /// Whom the scrolls in this dropdown belong to.
    @Entry var sliderScrolls: SliderScrolls?
}

/// Decides whether a scroll belongs to the slider under the pointer or to the page, for all sliders of
/// one dropdown.
///
/// A scroll belongs to what is under the pointer when it begins, and stays there until it ends. The
/// notches of a wheel are one scroll while they follow each other. A page that scrolls brings sliders
/// under a pointer that rests. So after a scroll of the page a slider answers only once the pointer
/// was moved.
@MainActor
final class SliderScrolls {
    /// A slider that can be scrolled.
    @MainActor
    final class Target {
        /// Moves the slider by a fraction of its range.
        var move: (Double) -> Void = { _ in }
        var isEnabled = true
        /// The part of the last step that the slider didn't take.
        var heldBack = 0.0
        weak var window: NSWindow?
    }

    private enum Owner {
        case page
        case slider(Target)
    }

    /// What a wheel notch moves, as a fraction of the range.
    static let notch = 0.05
    /// The trackpad travel, in points, that covers the whole range.
    static let fullSwipe = 200.0
    /// The seconds a wheel rests before the next notch is a new scroll.
    static let rest = 0.5
    /// How far the pointer moves, in points, to count as moved. A hand on a wheel shakes a little.
    static let moved = 5.0

    private var monitor: Any?
    private var targets: [Target] = []
    private weak var hovered: Target?
    private var owner = Owner.page
    private var lastTime = -Double.infinity
    /// Where the pointer was at the last scroll of the page.
    private var pagePlace: CGPoint?

    // MARK: Sliders

    /// Follows the scrolls of the app as long as a slider is on screen.
    func add(_ target: Target) {
        targets.append(target)
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let scroll = Scroll(event)
            let isTaken = MainActor.assumeIsolated { self?.takes(scroll) ?? false }
            return isTaken ? nil : event
        }
    }

    func remove(_ target: Target) {
        targets.removeAll { $0 === target }
        pointerLeft(target)
        if case .slider(let owning) = owner, owning === target { owner = .page }
        guard targets.isEmpty, let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }

    func pointerEntered(_ target: Target) { hovered = target }

    func pointerLeft(_ target: Target) { if hovered === target { hovered = nil } }

    // MARK: Scrolls

    /// What is needed of a scroll event, read on the spot.
    struct Scroll: Sendable {
        /// How far it moves upward, whichever way the Mac scrolls content.
        let upward: Double
        /// From a trackpad or a Magic Mouse, in points; else a notch of a wheel.
        let isPrecise: Bool
        let phase: NSEvent.Phase
        let isMomentum: Bool
        let time: TimeInterval
        let place: CGPoint
        /// The window it goes to; 0 without one.
        var windowNumber: Int

        init(_ event: NSEvent) {
            upward = event.scrollingDeltaY * (event.isDirectionInvertedFromDevice ? -1 : 1)
            isPrecise = event.hasPreciseScrollingDeltas
            phase = event.phase
            isMomentum = !event.momentumPhase.isEmpty
            time = event.timestamp
            place = event.cgEvent?.location ?? NSEvent.mouseLocation
            windowNumber = event.windowNumber
        }
    }

    /// Whether a slider takes `scroll`, moving it if so.
    func takes(_ scroll: Scroll) -> Bool {
        let isNew = scroll.isPrecise ? scroll.phase == .began : scroll.time - lastTime > Self.rest
        lastTime = scroll.time
        if isNew { owner = newOwner(of: scroll) }
        guard case .slider(let target) = owner, scroll.isPrecise || hovered === target, target.isEnabled else {
            owner = .page
            pagePlace = scroll.place
            return false
        }
        // The momentum after a swipe is taken too, or it would fling the page.
        guard !scroll.isMomentum, scroll.upward != 0 else { return true }
        if scroll.isPrecise {
            target.move(scroll.upward / Self.fullSwipe)
        } else {
            target.heldBack = 0
            target.move(scroll.upward > 0 ? Self.notch : -Self.notch)
        }
        return true
    }

    private func newOwner(of scroll: Scroll) -> Owner {
        guard let hovered else { return .page }
        // The pointer may have left with a dropdown that closed.
        if scroll.windowNumber > 0, scroll.windowNumber != hovered.window?.windowNumber { return .page }
        if let pagePlace, hypot(scroll.place.x - pagePlace.x, scroll.place.y - pagePlace.y) < Self.moved {
            return .page
        }
        hovered.heldBack = 0
        return .slider(hovered)
    }
}
