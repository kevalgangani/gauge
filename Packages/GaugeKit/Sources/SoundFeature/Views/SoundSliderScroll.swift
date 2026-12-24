import AppKit
import GaugeUI
import SwiftUI

/// Lets the scroll wheel or a trackpad move a slider while the pointer is over it.
///
/// - A mouse wheel notch moves it 5% of its range; on a trackpad, 200 points of finger travel
///   cover the whole range.
/// - Up raises it, whichever way the Mac scrolls content.
/// - A scroll that began elsewhere never moves it (``SliderScrolls``).
/// - Disabled, or in a picture of the dropdown (`\.isPicture`), it leaves the wheel alone.
struct SliderScrolling: ViewModifier {
    /// Moves the slider by a fraction of its range.
    let move: (Double) -> Void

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
                        if isHovering {
                            scrolls.pointerEntered(target, in: view.window)
                        } else {
                            scrolls.pointerLeft(target)
                        }
                    }
                }
                .onChange(of: isEnabled, initial: true) { target.isEnabled = isEnabled }
                .onAppear { scrolls.add(target) }
                .onDisappear { scrolls.remove(target) }
        }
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
    /// The dropdown's window, known once the pointer was on a slider.
    private weak var window: NSWindow?
    private var owner = Owner.page
    /// Whether the fingers left the trackpad, so only the momentum still belongs to the swipe.
    private var isSwipeOver = false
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

    func pointerEntered(_ target: Target, in window: NSWindow?) {
        hovered = target
        self.window = window
    }

    func pointerLeft(_ target: Target) { if hovered === target { hovered = nil } }

    // MARK: Scrolls

    /// What is needed of a scroll event, read on the spot.
    struct Scroll: Sendable {
        /// How far it moves upward, whichever way the Mac scrolls content.
        let upward: Double
        /// From a trackpad or a Magic Mouse, in points; else a notch of a wheel.
        let isPrecise: Bool
        let phase: NSEvent.Phase
        let momentumPhase: NSEvent.Phase
        let time: TimeInterval
        let place: CGPoint
        /// The window it goes to; 0 without one.
        var windowNumber: Int

        init(_ event: NSEvent) {
            upward = event.scrollingDeltaY * (event.isDirectionInvertedFromDevice ? -1 : 1)
            isPrecise = event.hasPreciseScrollingDeltas
            phase = event.phase
            momentumPhase = event.momentumPhase
            time = event.timestamp
            place = event.cgEvent?.location ?? NSEvent.mouseLocation
            windowNumber = event.windowNumber
        }

        var isMomentum: Bool { !momentumPhase.isEmpty }
        /// From fingers on a trackpad or a Magic Mouse, which say when they begin and end. The events of
        /// other mice don't, even those that are precise.
        var isSwipe: Bool { !phase.isEmpty || isMomentum }
    }

    /// Whether a slider takes `scroll`, moving it if so.
    func takes(_ scroll: Scroll) -> Bool {
        // A scroll in another window says nothing about this one. The pointer may have left with a dropdown
        // that closed, without a word.
        if scroll.windowNumber > 0, let window, scroll.windowNumber != window.windowNumber { return false }
        let isNew = scroll.isSwipe ? scroll.phase == .began : scroll.time - lastTime > Self.rest
        lastTime = scroll.time
        if isNew {
            owner = newOwner(of: scroll)
            isSwipeOver = false
        } else if isSwipeOver, !scroll.isMomentum {
            owner = .page
        }
        defer {
            if [.ended, .cancelled].contains(scroll.phase) { isSwipeOver = true }
            if [.ended, .cancelled].contains(scroll.momentumPhase) { owner = .page }
        }
        guard case .slider(let target) = owner, scroll.isSwipe || hovered === target, target.isEnabled else {
            owner = .page
            // Fingers that are only laid down, and lifted again, scroll nothing.
            if ![.mayBegin, .cancelled].contains(scroll.phase) { pagePlace = scroll.place }
            return false
        }
        // The momentum after a swipe is taken too, or it would fling the page.
        guard !scroll.isMomentum, scroll.upward != 0 else { return true }
        target.move(scroll.isPrecise ? scroll.upward / Self.fullSwipe : scroll.upward > 0 ? Self.notch : -Self.notch)
        return true
    }

    private func newOwner(of scroll: Scroll) -> Owner {
        guard let hovered else { return .page }
        if let pagePlace, hypot(scroll.place.x - pagePlace.x, scroll.place.y - pagePlace.y) < Self.moved {
            return .page
        }
        return .slider(hovered)
    }
}
