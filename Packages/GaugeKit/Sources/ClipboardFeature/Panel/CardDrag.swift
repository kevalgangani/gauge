import AppKit

/// Takes cards out of the panel into another app, with the mouse.
///
/// AppKit does the dragging: SwiftUI's has one `NSItemProvider`, which holds one file at most, and it doesn't say when
/// something was dropped.
@MainActor
final class CardDrag: NSObject, NSDraggingSource {
    /// A mouse button that is down on a card.
    private struct Press {
        let id: Int64
        let start: CGPoint
        /// What is dragged along: all that is selected, if the card is.
        let ids: [Int64]
        /// Whether its content was asked for.
        var isLoading = false
        /// What is offered; nil until it was read.
        var items: [NSPasteboardItem]?
    }

    /// How far the mouse moves before it is no click any more.
    private static let threshold: CGFloat = 4

    weak var model: PanelModel?
    /// Hands AppKit what is dragged.
    var drag: @MainActor (NSView, [NSDraggingItem], NSEvent, any NSDraggingSource) -> Void = { _, _, _, _ in }
    /// Runs once the mouse button was let go, with what was dragged, and whether an app took it.
    var onEnd: ([Int64], Bool) -> Void = { _, _ in }

    private var press: Press? {
        didSet {
            guard press == nil, oldValue != nil else { return }
            number += 1
            // Nobody waits for its files any more.
            if oldValue?.items == nil { model?.files.wake() }
        }
    }
    /// Another number for each press.
    private var number = 0
    /// What is being dragged now.
    private var dragged: [Int64]?

    var isDragging: Bool { dragged != nil }

    // MARK: The mouse

    /// Looks at each event of the left button before `window` gets it. True when a drag begins with it.
    func follow(_ event: NSEvent, in window: NSWindow) -> Bool {
        switch event.type {
        case .leftMouseDown: begin(event, in: window)
        case .leftMouseDragged: return move(event, in: window)
        default: press = nil
        }
        return false
    }

    /// Forgets the button that is down.
    func cancel() { press = nil }

    /// Forgets a drag that macOS never said the end of, as when the panel closed in the middle of it.
    func forget() { dragged = nil }

    private func begin(_ event: NSEvent, in window: NSWindow) {
        press = nil
        // With Control it opens the menu.
        guard let model, !event.modifierFlags.contains(.control), let content = window.contentView,
            let card = CardMenuView.card(at: event.locationInWindow, in: content), let id = card.id,
            !card.isUnderScrollBar(at: event.locationInWindow)
        else { return }
        let ids = model.selection.contains(id) ? model.selection : [id]
        press = Press(id: id, start: event.locationInWindow, ids: ids)
    }

    private func move(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard let model, let press, let content = window.contentView else { return false }
        let place = event.locationInWindow
        guard hypot(place.x - press.start.x, place.y - press.start.y) >= Self.threshold else { return false }
        if !press.isLoading { load(press, from: model) }
        guard let items = self.press?.items else { return false }
        self.press = nil
        guard !items.isEmpty else { return false }
        let shown = model.clips.filter { press.ids.contains($0.id) && !model.isHidden($0) }
        dragged = shown.map(\.id)
        drag(content, pictured(items, of: shown, at: content.convert(place, from: nil)), event, self)
        return true
    }

    /// Reads what is offered. Reading takes a moment, and the drag begins with the first move after it.
    private func load(_ press: Press, from model: PanelModel) {
        if let clip = model.clips.first(where: { $0.id == press.id }), model.isHidden(clip) {
            self.press = nil
            return model.paster.explain(.hidden)
        }
        if let refusal = model.refusal(of: .addToQueue, for: press.ids) {
            self.press = nil
            return model.paster.explain(refusal)
        }
        self.press?.isLoading = true
        // A paste that waits would close the panel under the pointer.
        model.interrupt()
        Task { [weak self, number] in
            let items = await model.draggedItems(press.ids) { [weak self] in number == self?.number }
            if let self, number == self.number { self.press?.items = items }
        }
    }

    // MARK: What is under the pointer

    /// The size of a tile under the pointer.
    private static let tile = CGSize(width: 56, height: 56)

    /// Each item with a tile that says only what kind it is: macOS draws it in a window that nobody can keep out of
    /// what others see of the screen.
    private func pictured(_ items: [NSPasteboardItem], of clips: [Clip], at place: CGPoint) -> [NSDraggingItem] {
        let kinds = Set(clips.map(\.kind))
        let picture = Self.picture(of: kinds.count == 1 ? kinds.first : nil, count: clips.count)
        return items.enumerated().map { index, item in
            let dragged = NSDraggingItem(pasteboardWriter: item)
            let shift = CGFloat(min(index, 4)) * 4 - Self.tile.width / 2
            dragged.setDraggingFrame(
                CGRect(origin: CGPoint(x: place.x + shift, y: place.y + shift), size: Self.tile), contents: picture)
            return dragged
        }
    }

    /// `kind` is nil for several kinds.
    private static func picture(of kind: ClipKind?, count: Int) -> NSImage {
        let name =
            switch kind {
            case .text: "text.alignleft"
            case .link: "link"
            case .image: "photo"
            case .files: "doc"
            case .color: "paintpalette"
            case nil: "square.stack"
            }
        return NSImage(size: tile, flipped: false) { rect in
            let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 11, yRadius: 11)
            NSColor.windowBackgroundColor.setFill()
            shape.fill()
            NSColor.separatorColor.setStroke()
            shape.stroke()
            let style = NSImage.SymbolConfiguration(pointSize: 22, weight: .regular)
                .applying(.init(paletteColors: [.labelColor]))
            if let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(style)
            {
                let size = symbol.size
                let lift: CGFloat = count > 1 ? 6 : 0
                symbol.draw(
                    in: CGRect(
                        x: rect.midX - size.width / 2, y: rect.midY - size.height / 2 + lift, width: size.width,
                        height: size.height))
            }
            if count > 1 {
                let text = NSAttributedString(
                    string: count.formatted(),
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.labelColor,
                    ])
                text.draw(at: CGPoint(x: rect.midX - text.size().width / 2, y: 5))
            }
            return true
        }
    }

    // MARK: NSDraggingSource

    /// Other apps get a copy. A file that they could move would be gone from where the user has it.
    static func operations(for context: NSDraggingContext) -> NSDragOperation {
        // Gauge's own search field would take it too.
        context == .outsideApplication ? .copy : []
    }

    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation { Self.operations(for: context) }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    func draggingSession(
        _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
    ) { ended(operation) }

    /// The button was let go. `operation` is empty when nobody took it.
    func ended(_ operation: NSDragOperation) {
        guard let ids = dragged else { return }
        dragged = nil
        onEnd(ids, !operation.isEmpty)
    }
}

/// What is offered.
extension CardDrag {
    /// What pasting `clips` would give: neighboring texts as one, and all else as an item of its own. A link is always
    /// offered as an address too, as some places take only that. Of what looks secret, only the text goes along, with
    /// the mark that keeps other apps from saving it. Files that are gone are left out.
    static func items(for clips: [Copied], _ settings: ClipboardSettings) -> [NSPasteboardItem] {
        let isPlain = settings.plainText
        return ClipJoiner.runs(of: clips, plainText: isPlain).flatMap { run -> [NSPasteboardItem] in
            let joined = ClipJoiner.join(
                run.clips, plainText: isPlain, separator: settings.separator,
                removesTracking: settings.removesTracking)
            guard case .one(var forms, let urls) = joined else { return [] }
            if run.clips.contains(where: \.isSecret) {
                forms.removeAll { $0.type != NSPasteboard.PasteboardType.string.rawValue }
                forms.append(ClipForm(type: IgnoreRules.concealedType, data: Data()))
            } else if !isPlain, run.clips.count == 1, let link = run.clips.first, link.kind == .link {
                let url = NSPasteboard.PasteboardType.URL.rawValue
                let address = settings.removesTracking ? LinkCleaner.cleaned(link.text) : link.text
                if !forms.contains(where: { $0.type == url }) {
                    forms.append(ClipForm(type: url, data: Data(address.utf8)))
                }
            }
            return Mac.items(forms, urls)
        }
    }
}

extension PanelModel {
    /// What is offered when the items `ids` are dragged out, without those that are hidden, as long as `isHeld`: the
    /// user may let go before their files are found.
    func draggedItems(_ ids: [Int64], while isHeld: @escaping () -> Bool = { true }) async -> [NSPasteboardItem] {
        let wait = PanelWait(paster.takeTurn(), writes: false, in: self)
        wait.isHeld = isHeld
        defer { wait.end() }
        let shown = clips.filter { ids.contains($0.id) && !isHidden($0) }
        let (found, leftOut) = await contents(of: shown, for: wait)
        if !leftOut.isEmpty, !found.isEmpty { paster.explain(.filesLeftOut) }
        return CardDrag.items(for: found.map(\.content), settings)
    }
}
