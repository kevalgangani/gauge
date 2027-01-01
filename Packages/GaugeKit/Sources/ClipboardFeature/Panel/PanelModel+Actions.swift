import Foundation

/// What can be done with an item.
enum PanelAction: Hashable {
    case paste, pastePlain, copy, addToQueue
    /// Shows a hidden item until the panel closes.
    case showHidden
    /// Doesn't hide it any more.
    case alwaysShow
    case edit, rename, copyImageText, openLink, refreshPreview, showInFinder, quickLook, pin, unpin
    /// Puts it into this collection; nil takes it out of the one it is in.
    case move(Int64?)
    case newCollection, delete
}

/// What the user does with the selected items.
extension PanelModel {
    /// What can be done with `ids`, in the order of the menu. Of several items only what all of them have.
    func actions(for ids: [Int64]) -> [PanelAction] {
        let chosen = listed(ids)
        guard let first = chosen.first else { return [] }
        let there = chosen.filter { !missing.contains($0.id) }
        var actions: [PanelAction] = []
        if !there.isEmpty {
            actions += [.paste, .pastePlain]
            if paster.canCopy(there.map(\.kind), plainText: false) { actions.append(.copy) }
            actions.append(.addToQueue)
        }
        if chosen.count == 1 { actions += ownActions(of: first) }
        actions.append(chosen.allSatisfy(\.isPinned) ? .unpin : .pin)
        actions += collections.map { .move($0.id) }
        if chosen.contains(where: { $0.collectionID != nil }) { actions.append(.move(nil)) }
        return actions + [.newCollection, .delete]
    }

    /// What is only for one item. What would show a hidden one is left out.
    private func ownActions(of clip: Clip) -> [PanelAction] {
        let isShown = !isHidden(clip)
        var actions: [PanelAction] = isShown ? [] : [.showHidden]
        if clip.isSecret { actions.append(.alwaysShow) }
        if isShown, [.text, .link, .color].contains(clip.kind) { actions.append(.edit) }
        actions.append(.rename)
        // An empty text says that there is none.
        if clip.kind == .image, isShown, clip.imageText != "" { actions.append(.copyImageText) }
        if clip.kind == .link, isShown {
            actions.append(.openLink)
            if settings.linkPreviews { actions.append(.refreshPreview) }
        }
        if !missing.contains(clip.id) {
            if clip.kind == .files { actions.append(.showInFinder) }
            if isShown { actions.append(.quickLook) }
        }
        return actions
    }

    /// The loaded items among `ids`, in the order they are shown.
    private func listed(_ ids: [Int64]) -> [Clip] {
        let ids = Set(ids)
        return clips.filter { ids.contains($0.id) }
    }

    /// Does `action` with what is selected, if it can be done with that. Pinning what is pinned lets it go, as one key
    /// does both.
    func perform(_ action: PanelAction) async {
        guard await isReady() else { return }
        let offered = actions(for: selection)
        let action = action == .pin && !offered.contains(.pin) ? .unpin : action
        let chosen = listed(selection)
        guard offered.contains(action), let clip = chosen.first else { return }
        problem = nil
        let there = chosen.filter { !missing.contains($0.id) }
        switch action {
        case .paste, .pastePlain: await paste(there, plainText: action == .pastePlain)
        case .copy: await copy(there)
        // The queue stays when the panel closes, and hides what is hidden.
        case .addToQueue: addToQueue(there.map { $0.isSecret ? $0.withoutContent : $0 })
        case .edit, .rename, .newCollection: ask(action, about: clip)
        case .alwaysShow, .pin, .unpin, .move, .delete: await change(chosen.map(\.id), by: action)
        default: await look(at: clip, by: action)
        }
    }

    /// Pastes the item at place `number` of the list, counted from 1.
    func quickPaste(_ number: Int) async {
        guard await isReady(), clips.indices.contains(number - 1) else { return }
        select(clips[number - 1].id, extending: false, range: false)
        await perform(.paste)
    }

    private func ask(_ action: PanelAction, about clip: Clip) {
        switch action {
        case .edit: dialog = .edit(clip)
        case .rename: dialog = .rename(clip)
        default: dialog = .newCollection(for: selection)
        }
    }

    // MARK: Pasting and copying

    private func paste(_ clips: [Clip], plainText: Bool) async {
        guard !isPasting else { return }
        isPasting = true
        defer {
            isPasting = false
            if !isOpen { recorder.resumeCleaning() }
        }
        let (opening, app) = (opening, app)
        let items = await contents(of: clips)
        guard !items.isEmpty, isOpen, opening == self.opening else { return }
        // A mix that can't be pasted now is refused with the panel open, and stays selected.
        if paster.canPaste || paster.canCopy(items.map(\.content.kind), plainText: plainText) {
            closePanel()
            didClose()
        }
        let outcome = await paster.paste(items.map(\.content), plainText: plainText, into: app)
        let done =
            switch outcome {
            case .pasted, .copied: items.count
            case .stopped(let done): done
            case .refused, .failed: 0
            }
        await moveToFront(items.prefix(done).map(\.id))
        await keepSelected(items.dropFirst(done).map(\.id))
    }

    /// Copies also when the panel is closed right after the key.
    private func copy(_ clips: [Clip]) async {
        let items = await contents(of: clips)
        guard !items.isEmpty, paster.copy(items.map(\.content), plainText: false) == .copied else { return }
        await moveToFront(items.map(\.id))
        await load()
    }

    /// All that was copied as `clips`. What is gone is left out, and when that is everything, ``problem`` says so.
    private func contents(of clips: [Clip]) async -> [(id: Int64, content: Copied)] {
        // Writing the file anew can take seconds.
        store.interruptCleaning()
        var contents: [(id: Int64, content: Copied)] = []
        do {
            for clip in clips {
                guard let content = try await store.content(clip.id) else { continue }
                if content.kind == .files, await content.foundFiles().isEmpty {
                    setMissing(clip.id, true)
                } else {
                    contents.append((clip.id, content))
                }
            }
        } catch {
            log(error)
            contents = []
        }
        if contents.isEmpty { fail() }
        return contents
    }

    /// What was asked for is done, so nothing is said when only this fails.
    private func moveToFront(_ ids: [Int64]) async {
        do { try await store.touch(ids) } catch { log(error) }
    }

    // MARK: Looking at one

    private func look(at clip: Clip, by action: PanelAction) async {
        switch action {
        case .showHidden:
            do { try await reveal(clip.id) } catch {
                log(error)
                fail()
            }
        case .copyImageText: await copyImageText(of: clip)
        case .openLink: await openLink(clip)
        case .refreshPreview: await refresh(clip.id)
        case .showInFinder:
            guard let content = await contents(of: [clip]).first?.content else { return }
            showInFinder(await content.foundFiles())
        case .quickLook: quickLook(clip)
        default: break
        }
    }

    private func copyImageText(of clip: Clip) async {
        var text = clip.imageText
        if text == nil { text = await readImage(clip.id) }
        guard let text, !text.isEmpty else { return fail() }
        let copied = Copied(kind: .text, text: text, forms: [ClipForm(plainText: text)], source: ClipSource())
        _ = paster.copy([copied], plainText: true)
    }

    /// Opens the whole address, if it is one on the web.
    private func openLink(_ clip: Clip) async {
        guard let content = await contents(of: [clip]).first?.content else { return }
        guard let url = URL(string: content.text), ["http", "https"].contains(url.scheme?.lowercased()) else {
            return fail()
        }
        openURL(url)
    }

    // MARK: Changing

    private func change(_ ids: [Int64], by action: PanelAction) async {
        switch action {
        case .alwaysShow: await change { for id in ids { try await $0.stopHiding(id) } }
        case .pin, .unpin: await change { try await $0.setPinned(action == .pin, ids) }
        case .move(let collection): await change { try await $0.move(ids, toCollection: collection) }
        case .delete:
            // One is deleted at once, and several only after a question.
            if ids.count == 1 { await delete(ids) } else { dialog = .delete(ids) }
        default: break
        }
    }

    /// Changes something in the store and shows it. False when that failed, and ``problem`` says so.
    @discardableResult
    func change(_ body: (ClipStore) async throws -> Void) async -> Bool {
        problem = nil
        do {
            try await body(store)
        } catch {
            log(error)
            fail()
            return false
        }
        await load()
        return true
    }

    /// Says that what the user wanted wasn't done.
    func fail() { if isOpen { problem = .action } }

    /// The errors of the store have codes only.
    func log(_ error: any Error, in function: StaticString = #function) {
        ClipFiles.logger.error(
            "The panel's \(function, privacy: .public) failed: \(String(describing: error), privacy: .public)")
    }
}

extension Copied {
    /// Its files that are still there, looked for off the main thread: a slow disk can take its time.
    @concurrent func foundFiles() async -> [URL] { ClipJoiner.urls(of: self) }
}
