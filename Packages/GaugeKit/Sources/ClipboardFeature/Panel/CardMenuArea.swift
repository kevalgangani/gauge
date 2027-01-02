import AppKit
import SwiftUI

/// Lies over a card and takes only the clicks that open its menu, and a mouse's wheel.
struct CardMenuArea: NSViewRepresentable {
    let model: PanelModel
    let id: Int64

    func makeNSView(context: Context) -> CardMenuView { CardMenuView() }

    func updateNSView(_ view: CardMenuView, context: Context) {
        (view.model, view.id) = (model, id)
        view.isMirrored = context.environment.layoutDirection == .rightToLeft
        view.isCovered = !context.environment.isEnabled
    }
}

final class CardMenuView: NSView {
    var model: PanelModel?
    var id: Int64?
    /// Whether the strip begins at the right.
    var isMirrored = false
    /// Whether a dialog lies over it.
    var isCovered = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        let event = NSApp.currentEvent
        guard !isCovered else { return nil }
        return Self.opensMenu(event) || Self.isWheel(event) ? super.hitTest(point) : nil
    }

    /// Whether a wheel was turned that goes up and down only. It moves nothing in a strip otherwise.
    private static func isWheel(_ event: NSEvent?) -> Bool {
        guard let event, event.type == .scrollWheel else { return false }
        return !event.hasPreciseScrollingDeltas && event.scrollingDeltaX == 0
    }

    override func scrollWheel(with event: NSEvent) {
        guard Self.isWheel(event), let strip = enclosingScrollView else { return super.scrollWheel(with: event) }
        StripScroller.move(strip, by: (isMirrored ? 1 : -1) * event.scrollingDeltaY * 24)
    }

    private static func opensMenu(_ event: NSEvent?) -> Bool {
        switch event?.type {
        case .rightMouseDown, .rightMouseUp: true
        case .leftMouseDown, .leftMouseUp: event?.modifierFlags.contains(.control) == true
        default: false
        }
    }

    override func mouseDown(with event: NSEvent) { rightMouseDown(with: event) }

    override func rightMouseDown(with event: NSEvent) {
        guard let model, let id else { return }
        model.choose(for: id)
        ClipMenu.open(for: model, in: window, at: event.locationInWindow, of: id)
    }

    override func isAccessibilityElement() -> Bool { false }

    /// The one that is seen at `place`, a point in the window.
    static func card(at place: CGPoint, in view: NSView) -> CardMenuView? {
        if let card = view as? CardMenuView {
            // What is visible is more than the view: views don't clip.
            let sight = card.visibleRect.intersection(card.bounds)
            return sight.contains(card.convert(place, from: nil)) ? card : nil
        }
        return view.subviews.lazy.compactMap { card(at: place, in: $0) }.first
    }

    /// Whether the scroll bar lies over it at `place`, a point in the window, and would get a click there.
    func isUnderScrollBar(at place: CGPoint) -> Bool {
        guard let strip = enclosingScrollView else { return false }
        return strip.hitTest(strip.superview?.convert(place, from: nil) ?? place) is NSScroller
    }

    /// Whether `place`, a point in the window, is on the scroll bar of the cards in `view`, or in their strip with a
    /// card beside it.
    static func isAmongCards(_ place: CGPoint, in view: NSView) -> Bool {
        let cards = all(in: view)
        guard let strip = cards.first?.enclosingScrollView else { return false }
        if strip.hitTest(strip.superview?.convert(place, from: nil) ?? place) is NSScroller { return true }
        let row = cards.reduce(CGRect.null) { $0.union($1.convert($1.bounds, to: nil)) }
        let sight = strip.convert(strip.bounds, to: nil)
        return sight.contains(place) && row.insetBy(dx: -CardStrip.gap, dy: -sight.height).contains(place)
    }

    private static func all(in view: NSView) -> [CardMenuView] {
        (view as? CardMenuView).map { [$0] } ?? view.subviews.flatMap { all(in: $0) }
    }

    /// The one over the card of `id`, if that is built.
    static func find(_ id: Int64, in view: NSView) -> CardMenuView? {
        if let card = view as? CardMenuView, card.id == id { return card }
        return view.subviews.lazy.compactMap { find(id, in: $0) }.first
    }
}

/// Moves the strip of cards where SwiftUI can't.
@MainActor
final class StripScroller {
    private weak var place: NSView?
    /// How far the strip was scrolled from its first card.
    private var start: CGFloat = 0

    /// Goes into the strip, to find the scroll view around it.
    var finder: some View { Finder(scroller: self).accessibilityHidden(true) }

    private struct Finder: NSViewRepresentable {
        let scroller: StripScroller

        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            scroller.place = view
            return view
        }

        func updateNSView(_ view: NSView, context: Context) { scroller.place = view }
    }

    /// Notes how far the strip is scrolled, before it gets other cards. To be called while SwiftUI makes them.
    /// `isMirrored`: whether the strip begins at the right.
    func note(isMirrored: Bool) {
        guard let strip = place?.enclosingScrollView, let whole = strip.documentView?.frame.width else { return }
        let sight = strip.contentView.bounds
        start = isMirrored ? whole - sight.maxX : sight.minX
    }

    /// Keeps the cards in sight where they were when ``note(isMirrored:)`` was called last, though items came or went
    /// before them, by the first that stayed in its row. At the start of the strip it does nothing, so a new item is
    /// seen.
    ///
    /// SwiftUI does so by itself at times, and at others not. So this goes to a place and not by a distance, and only
    /// once for each new list: at worst the strip jumps. `width`: what each card takes, with the gap. `edge`: what is
    /// before the first.
    func keepInPlace(_ old: [Int64], _ new: [Int64], width: CGFloat, edge: CGFloat, isMirrored: Bool) {
        guard let strip = place?.enclosingScrollView, let whole = strip.documentView?.frame.width, start > edge
        else { return }
        let sight = strip.contentView.bounds
        let inSight = Int((start - edge) / width)...Int((start - edge + sight.width) / width)
        guard let moved = Self.shift(of: inSight, old, new) else { return }
        let start = min(max(start + CGFloat(moved) * width, 0), max(whole - sight.width, 0))
        strip.contentView.setBoundsOrigin(
            CGPoint(x: isMirrored ? whole - sight.width - start : start, y: sight.minY))
        strip.reflectScrolledClipView(strip.contentView)
    }

    /// How many places the first card at `places` of `old` that stayed in its row went on; nil when none did.
    private static func shift(of places: ClosedRange<Int>, _ old: [Int64], _ new: [Int64]) -> Int? {
        let now = Dictionary(new.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        var gone = old.prefix(places.lowerBound).count { now[$0] == nil }
        for index in places where old.indices.contains(index) {
            guard let place = now[old[index]] else {
                gone += 1
                continue
            }
            // One whose item was used again went to the front, past more than what was deleted.
            if place >= index - gone { return place - index }
        }
        return nil
    }

    static func move(_ strip: NSScrollView, by distance: CGFloat) {
        let (sight, whole) = (strip.contentView.bounds, strip.documentView?.frame.width ?? 0)
        let start = min(max(sight.minX + distance, 0), max(whole - sight.width, 0))
        strip.contentView.scroll(to: CGPoint(x: start, y: sight.minY))
        strip.reflectScrolledClipView(strip.contentView)
    }
}
