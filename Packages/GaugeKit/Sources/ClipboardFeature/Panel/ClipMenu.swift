import AppKit
import SwiftUI

/// What can be done with items, as the menu of a card, and for VoiceOver.
@MainActor
struct ClipMenu {
    let model: PanelModel
    let ids: [Int64]

    /// What is offered. When Gauge only copies, pasting would be the same as Copy.
    var offered: [PanelAction] {
        model.actions(for: ids).filter { model.settings.pastes || ![.paste, .pastePlain].contains($0) }
    }

    /// Does `action` with the items, and selects them before if they aren't.
    func run(_ action: PanelAction) {
        if let id = ids.last { model.choose(for: id) }
        Task { await model.perform(action) }
    }

    // MARK: Names

    /// What `action` is called, also where nothing around it says more.
    func name(of action: PanelAction) -> String {
        switch action {
        case .paste:
            ids.count > 1
                ? String(localized: "Paste \(ids.count) Items", bundle: .module)
                : String(localized: "Paste", bundle: .module)
        case .pastePlain: String(localized: "Paste as Plain Text", bundle: .module)
        case .copy: String(localized: "Copy", bundle: .module)
        case .addToQueue: String(localized: "Add to Queue", bundle: .module)
        case .pin: String(localized: "Pin", bundle: .module)
        case .unpin: String(localized: "Unpin", bundle: .module)
        case .move(let id?): String(localized: "Move to \(collection(id)?.name ?? "")", bundle: .module)
        case .move(nil): String(localized: "Remove from Collection", bundle: .module)
        case .newCollection: String(localized: "New Collection…", bundle: .module)
        case .delete: String(localized: "Delete", bundle: .module)
        default: nameForOne(action)
        }
    }

    private func nameForOne(_ action: PanelAction) -> String {
        switch action {
        case .showHidden: String(localized: "Show Hidden Text", bundle: .module)
        case .alwaysShow: String(localized: "Always Show", bundle: .module)
        case .edit: String(localized: "Edit…", bundle: .module)
        case .rename: String(localized: "Rename…", bundle: .module)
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

    /// The keys the panel has for an action, to be shown beside it.
    private static let keys: [PanelAction: (String, NSEvent.ModifierFlags)] = [
        .paste: ("\r", []), .pastePlain: ("\r", .shift), .copy: ("c", .command), .edit: ("e", .command),
        .quickLook: (" ", []), .pin: ("p", .command), .unpin: ("p", .command), .delete: ("\u{8}", .command),
    ]

    func menu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        var last = 0
        for action in offered where action != .move(nil) {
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
            return item
        }
        let members = model.clips.filter { ids.contains($0.id) && $0.collectionID == id }.count
        let isIn = members == ids.count
        // Choosing the one they are in takes them out.
        let item = ClipMenuItem(collection.name) { run(isIn ? .move(nil) : action) }
        item.state = isIn ? .on : members > 0 ? .mixed : .off
        item.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(
                .init(paletteColors: [collection.color.native]).applying(.init(pointSize: 9, weight: .regular)))
        return item
    }

    /// Opens the menu of what is selected, at the focused card in `window`: for ⌘K, and the button that says so.
    static func open(for model: PanelModel, in window: NSWindow?) {
        guard let id = model.selection.last, let content = window?.contentView else { return }
        let menu = ClipMenu(model: model, ids: model.selection).menu()
        // The card may be scrolled out of sight.
        var place = CGPoint(x: content.bounds.midX, y: content.bounds.midY)
        if let card = CardMenuView.find(id, in: content) {
            let onCard = card.convert(CGPoint(x: 40, y: card.bounds.midY), to: content)
            if content.bounds.contains(onCard) { place = onCard }
        }
        menu.popUp(positioning: nil, at: place, in: content)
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

extension CollectionColor {
    /// The system's color of that name, for AppKit.
    var native: NSColor {
        switch self {
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .mint: .systemMint
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .pink: .systemPink
        }
    }
}

/// What the cards ask of the model.
extension PanelModel {
    /// What a menu on the card of `id` is for: all that is selected if that card is, or else only it.
    func targets(of id: Int64) -> [Int64] { selection.contains(id) ? selection : [id] }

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
