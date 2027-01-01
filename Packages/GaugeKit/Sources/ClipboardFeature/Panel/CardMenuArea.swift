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
    }
}

final class CardMenuView: NSView {
    var model: PanelModel?
    var id: Int64?
    /// Whether the strip begins at the right.
    var isMirrored = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        let event = NSApp.currentEvent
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

    /// Keeps the cards in sight where they are when items come or go before them. At the start of the strip it does
    /// nothing, so a new item is seen.
    ///
    /// `width`: what each card takes, with the gap. `edge`: what is before the first. `isMirrored`: whether that is at
    /// the right.
    func keepInPlace(_ old: [Int64], _ new: [Int64], width: CGFloat, edge: CGFloat, isMirrored: Bool) {
        guard let strip = place?.enclosingScrollView, let whole = strip.documentView?.frame.width else { return }
        let sight = strip.contentView.bounds
        let start = isMirrored ? whole - sight.maxX : sight.minX
        let index = Int((start - edge) / width)
        guard start > edge, old.indices.contains(index), let now = new.firstIndex(of: old[index]) else { return }
        // When the strip gets its new length, SwiftUI keeps what is before the sight as long as it is now.
        let distance = CGFloat(now - index) * width
        strip.contentView.setBoundsOrigin(CGPoint(x: sight.minX + (isMirrored ? -distance : distance), y: sight.minY))
        strip.reflectScrolledClipView(strip.contentView)
    }

    static func move(_ strip: NSScrollView, by distance: CGFloat) {
        let (sight, whole) = (strip.contentView.bounds, strip.documentView?.frame.width ?? 0)
        let start = min(max(sight.minX + distance, 0), max(whole - sight.width, 0))
        strip.contentView.scroll(to: CGPoint(x: start, y: sight.minY))
        strip.reflectScrolledClipView(strip.contentView)
    }
}
