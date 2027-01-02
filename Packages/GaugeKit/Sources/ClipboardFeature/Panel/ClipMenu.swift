import AppKit
import SwiftUI

/// What can be done with `ids`, as a menu and for VoiceOver. What is chosen is done with those, whatever is selected by
/// then.
@MainActor
struct ClipMenu {
    let model: PanelModel
    let ids: [Int64]

    /// What is offered. When Gauge only copies, pasting would be the same as Copy.
    var offered: [PanelAction] {
        model.actions(for: ids).filter { model.settings.pastes || ![.paste, .pastePlain].contains($0) }
    }

    /// Does `action` with the items. One that is off says why.
    func run(_ action: PanelAction) { Task { await model.perform(action, on: ids) } }

    // MARK: Names

    /// What `action` is called, also where nothing around it says more.
    func name(of action: PanelAction) -> String {
        switch action {
        case .paste where ids.count > 1: String(localized: "Paste \(ids.count) Items", bundle: .module)
        case .paste: String(localized: "Paste", bundle: .module)
        case .pastePlain: String(localized: "Paste as Plain Text", bundle: .module)
        case .copy: String(localized: "Copy", bundle: .module)
        case .addToQueue: String(localized: "Add to Queue", bundle: .module)
        case .pin: String(localized: "Pin", bundle: .module)
        case .unpin: String(localized: "Unpin", bundle: .module)
        case .move(let id?): String(localized: "Move to \(collection(id)?.name ?? "")", bundle: .module)
        case .move(nil): String(localized: "Remove from Collection", bundle: .module)
        default: otherName(action)
        }
    }

    private func otherName(_ action: PanelAction) -> String {
        switch action {
        case .showHidden: String(localized: "Show Hidden Text", bundle: .module)
        case .alwaysShow: String(localized: "Always Show", bundle: .module)
        case .edit: String(localized: "Edit…", bundle: .module)
        case .rename: String(localized: "Rename…", bundle: .module)
        case .newCollection: String(localized: "New Collection…", bundle: .module)
        case .delete: String(localized: "Delete", bundle: .module)
        default: nameOfLook(action)
        }
    }

    /// The names of what shows an item elsewhere.
    private func nameOfLook(_ action: PanelAction) -> String {
        switch action {
        case .copyImageText: String(localized: "Copy Text from Image", bundle: .module)
        case .openLink: String(localized: "Open Link", bundle: .module)
        case .refreshPreview: String(localized: "Refresh Preview", bundle: .module)
        case .showInFinder: String(localized: "Show in Finder", bundle: .module)
        case .quickLook: String(localized: "Quick Look", bundle: .module)
        default: ""
        }
    }

    private func collection(_ id: Int64) -> ClipCollection? { model.collections.first { $0.id == id } }

    // MARK: The menu

    /// The keys the panel has for an action, to be shown beside it. Not Return for Paste and Space for Quick Look: in
    /// an open menu these choose the line that is marked.
    private static let keys: [PanelAction: (String, NSEvent.ModifierFlags)] = [
        .pastePlain: ("\r", .shift), .copy: ("c", .command), .edit: ("e", .command),
        .pin: ("p", .command), .unpin: ("p", .command), .delete: ("\u{8}", .command),
    ]

    /// `fromClick`: whether it opens with a click on a card. Then it leaves out what can't be done, as such menus do.
    /// That of ⌘K has all there is, always at the same place, and says why something is off.
    func menu(fromClick: Bool = false) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        var last = 0
        for action in offered where action != .move(nil) && !(fromClick && isLeftOut(action)) {
            let part = part(of: action)
            if part != last, !menu.items.isEmpty { menu.addItem(.separator()) }
            if part != last, part == 2 {
                menu.addItem(.sectionHeader(title: String(localized: "Collection", bundle: .module)))
            }
            last = part
            menu.addItem(item(for: action))
        }
        return menu
    }

    /// Whether a menu that opens with a click goes without `action`. Copy and Paste are in every such menu of macOS.
    private func isLeftOut(_ action: PanelAction) -> Bool {
        ![.paste, .copy].contains(action) && model.refusal(of: action, for: ids) != nil
    }

    /// Between two parts is a line.
    private func part(of action: PanelAction) -> Int {
        switch action {
        case .paste, .pastePlain, .copy, .addToQueue: 0
        case .move, .newCollection: 2
        case .delete: 3
        default: 1
        }
    }

    private func item(for action: PanelAction) -> NSMenuItem {
        guard case .move(let id?) = action, let collection = collection(id) else {
            let item = ClipMenuItem(name(of: action)) { run(action) }
            if let (key, modifiers) = Self.keys[action] {
                (item.keyEquivalent, item.keyEquivalentModifierMask) = (key, modifiers)
            }
            if let refusal = model.refusal(of: action, for: ids) {
                item.isEnabled = false
                item.toolTip = [refusal.title, refusal.detail].compactMap { $0.map { String(localized: $0) } }
                    .joined(separator: "\n")
            }
            return item
        }
        let members = model.clips.filter { ids.contains($0.id) && $0.collectionID == id }.count
        let isIn = members == ids.count
        // Choosing the one they are in takes them out.
        let item = ClipMenuItem(collection.name) { run(isIn ? .move(nil) : action) }
        item.state = isIn ? .on : members > 0 ? .mixed : .off
        item.image = collection.color.dot
        // Otherwise menus there have no pictures.
        if #available(macOS 27, *) { item.preferredImageVisibility = .visible }
        return item
    }

    /// Opens the menu of what is selected in `window`: for ⌘K and the button that says so at the focused card, and for
    /// a click on a card at `place`, a point in the window. With `id` only if that card is still selected by then.
    /// `popUp` shows it.
    static func open(
        for model: PanelModel, in window: NSWindow?, at place: CGPoint? = nil, of id: Int64? = nil,
        popUp: @escaping @MainActor (NSMenu, CGPoint, NSView) -> Void = PanelDesktop().popUp
    ) {
        Task { [weak window] in
            let ids = await model.idsForMenu()
            guard let last = ids.last, id.map(ids.contains) ?? true, let content = window?.contentView else { return }
            let menu = ClipMenu(model: model, ids: ids)
            let point = place.map { content.convert($0, from: nil) } ?? middle(of: last, in: content)
            // Not within this task: nothing else would run on the main actor until the menu closes.
            RunLoop.main.perform {
                MainActor.assumeIsolated { popUp(menu.menu(fromClick: place != nil), point, content) }
            }
        }
    }

    /// A point on the card of `id`, or the panel's middle when that is out of sight.
    private static func middle(of id: Int64, in content: NSView) -> CGPoint {
        if let card = CardMenuView.find(id, in: content) {
            // Where the card begins.
            let start = card.isMirrored ? card.bounds.maxX - 40 : 40
            let point = card.convert(CGPoint(x: start, y: card.bounds.midY), to: content)
            if content.bounds.contains(point) { return point }
        }
        return CGPoint(x: content.bounds.midX, y: content.bounds.midY)
    }
}

/// A menu's line that runs a closure.
private final class ClipMenuItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(choose), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError("It is never in a file") }

    @objc private func choose() { run() }
}

/// What the cards ask of the model.
extension PanelModel {
    /// Selects `id` before its menu opens, unless it is selected already, alone or with others.
    func choose(for id: Int64) {
        if !selection.contains(id) { select(id, extending: false, range: false) }
    }

    /// Selects as a click on the card of `id` does while `keys` are held.
    func click(_ id: Int64, _ keys: NSEvent.ModifierFlags) {
        select(id, extending: keys.contains(.command), range: keys.contains(.shift))
    }

    /// The name of the collection `clip` is in.
    func collectionName(of clip: Clip) -> String? {
        clip.collectionID.flatMap { id in collections.first { $0.id == id }?.name }
    }
}
