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
    /// What can be done with `ids`, in the order of the menu. Of several items only what all of them have. Some of it
    /// can be off for now, which ``refusal(of:for:)`` tells.
    func actions(for ids: [Int64]) -> [PanelAction] { actions(of: listed(ids)) }

    private func actions(of chosen: [Clip]) -> [PanelAction] {
        guard let first = chosen.first else { return [] }
        var actions: [PanelAction] = [.paste, .pastePlain, .copy, .addToQueue]
        if chosen.count == 1 { actions += ownActions(of: first) }
        actions.append(chosen.allSatisfy(\.isPinned) ? .unpin : .pin)
        actions += collections.map { .move($0.id) }
        if chosen.contains(where: { $0.collectionID != nil }) { actions.append(.move(nil)) }
        return actions + [.newCollection, .delete]
    }

    /// Why `action`, one of ``actions(for:)``, is off for `ids` now, in words for the user; nil when it can be done.
    /// Files that are gone don't keep the other items from being pasted.
    func refusal(of action: PanelAction, for ids: [Int64]) -> ClipboardNotice? {
        refusal(of: action, with: listed(ids))
    }

    private func refusal(of action: PanelAction, with chosen: [Clip]) -> ClipboardNotice? {
        let kinds = chosen.filter { !missing.contains($0.id) }.map(\.kind)
        switch action {
        case .paste, .pastePlain, .copy, .addToQueue, .showInFinder, .quickLook:
            if kinds.isEmpty, !chosen.isEmpty { return .filesGone }
        default: return nil
        }
        return switch action {
        case .paste, .pastePlain: paster.refusal(toPaste: kinds, plainText: action == .pastePlain)
        case .copy: paster.canCopy(kinds, plainText: false) ? nil : .notTogether
        default: nil
        }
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
        if clip.kind == .files { actions.append(.showInFinder) }
        if isShown { actions.append(.quickLook) }
        return actions
    }

    /// The loaded items among `ids`, in the order they are shown.
    private func listed(_ ids: [Int64]) -> [Clip] {
        let ids = Set(ids)
        return clips.filter { ids.contains($0.id) }
    }

    /// Does `action`, if it can be done, and says why not when it is off. Without `ids`, pinning what is pinned lets
    /// it go, as one key does both.
    ///
    /// `ids`: what it is for, as a menu or dialog has it. They needn't be selected or listed any more, and those that
    /// were deleted are left out. Without them it is for what is selected. Right after typing it waits for the results
    /// then, but deletes nothing: nobody has seen what that would be.
    func perform(_ action: PanelAction, on ids: [Int64]? = nil) async {
        await perform(action, on: ids, paster.takeTurn())
    }

    private func perform(_ action: PanelAction, on ids: [Int64]?, _ turn: PasteTurn) async {
        if action == .paste || action == .pastePlain { paster.beginPanelPaste(turn) }
        defer { paster.endPanelPaste(turn) }
        noteChoice()
        // A menu says which of the two it means.
        let isToggle = action == .pin && ids == nil
        let ids = ids ?? (action == .delete ? idsToDelete : nil)
        guard let chosen = await chosen(ids), let clip = chosen.first else { return }
        let offered = actions(of: chosen)
        let action = isToggle && !offered.contains(.pin) ? .unpin : action
        guard offered.contains(action) else { return }
        problem = nil
        if let refusal = refusal(of: action, with: chosen) { return paster.explain(refusal) }
        let there = chosen.filter { !missing.contains($0.id) }
        switch action {
        case .paste, .pastePlain: await paste(there, plainText: action == .pastePlain, turn)
        case .copy: await copy(there, turn)
        // The queue stays when the panel closes, and hides what is hidden.
        case .addToQueue: addToQueue(there.map { $0.isSecret ? $0.withoutContent : $0 })
        case .edit, .rename, .newCollection: ask(action, about: chosen)
        case .alwaysShow, .pin, .unpin, .move, .delete: await change(chosen.map(\.id), by: action)
        default: await look(at: clip, by: action, turn)
        }
    }

    /// Begins `action` for a key that is pressed now. What is deleted is decided at once, and not when the action
    /// begins.
    @discardableResult
    func press(_ action: PanelAction) -> Task<Void, Never> {
        let ids = action == .delete ? idsToDelete : nil
        return Task { await perform(action, on: ids) }
    }

    private var idsToDelete: [Int64] { awaitsSelection ? [] : selection }

    /// The items for `ids`, or for what is selected, as they are in the list. Nil when the panel was closed meanwhile.
    private func chosen(_ ids: [Int64]?) async -> [Clip]? {
        guard let ids else { return await isReady() ? listed(selection) : nil }
        let (opening, listed) = (opening, listed(ids))
        // The others were deleted, or the list is of something else now.
        guard isOpen, listed.count < Set(ids).count else { return isOpen ? listed : nil }
        do {
            let found = try await store.clips(ids)
            return isOpen && opening == self.opening ? found.map(presentable) : nil
        } catch {
            log(error)
            fail(in: opening)
            return nil
        }
    }

    /// Pastes the item at place `number` of the list, counted from 1.
    func quickPaste(_ number: Int) async {
        let turn = paster.takeTurn()
        paster.beginPanelPaste(turn)
        defer { paster.endPanelPaste(turn) }
        guard await isReady(), clips.indices.contains(number - 1) else { return }
        select(clips[number - 1].id, extending: false, range: false)
        await perform(.paste, on: nil, turn)
    }

    private func ask(_ action: PanelAction, about chosen: [Clip]) {
        guard let clip = chosen.first else { return }
        switch action {
        case .edit: dialog = .edit(clip)
        case .rename: dialog = .rename(clip)
        default: dialog = .newCollection(for: chosen.map(\.id))
        }
    }

    // MARK: Pasting and copying

    private func paste(_ clips: [Clip], plainText: Bool, _ turn: PasteTurn) async {
        guard !isPasting else { return }
        let (app, opening) = (app, opening)
        let items = await contents(of: clips)
        await paster.waitForLast()
        guard isOpen, opening == self.opening else { return }
        // The user may have pressed the key again, or copied something here. What another app copied stops no paste
        // that was asked for.
        guard !items.isEmpty, !isPasting, paster.isNewest(turn) else { return }
        isPasting = true
        defer {
            isPasting = false
            if !isOpen { recorder.resumeCleaning() }
        }
        // A mix that can't be pasted now is refused with the panel open, and stays selected.
        if paster.refusal(toPaste: items.map(\.content.kind), plainText: plainText) == nil {
            closePanel()
            didClose()
        }
        await waitForReturn(of: app)
        // Here too, only what the user chose meanwhile stops it.
        guard paster.isNewest(turn) else { return }
        let outcome = await paster.paste(items.map(\.content), plainText: plainText, into: app, in: turn)
        let done =
            switch outcome {
            case .pasted, .copied: items.count
            case .stopped(let done): done
            case .refused, .failed: 0
            }
        await moveToFront(items.prefix(done).map(\.id))
        await keepSelected(items.dropFirst(done).map(\.id))
    }

    /// How long an app that gets the focus back from a dropdown of Gauge is waited for.
    static let returnTime: Duration = .seconds(1)
    private static let returnSteps = 20

    /// Waits while Gauge is still in front, until `app` or another one is. It is at most ``returnTime``.
    private func waitForReturn(of app: pid_t?) async {
        guard app != nil, !isOpen else { return }
        for _ in 0..<Self.returnSteps {
            guard recorder.mac.frontPID() == getpid() else { return }
            await recorder.mac.sleep(Self.returnTime / Self.returnSteps)
        }
    }

    /// Copies also when the panel is closed right after the key, but not over what was copied meanwhile.
    private func copy(_ clips: [Clip], _ turn: PasteTurn) async {
        let items = await contents(of: clips, evenIfClosed: true)
        guard !items.isEmpty, await paster.copy(items.map(\.content), plainText: false, in: turn) else { return }
        let ids = Set(items.map(\.id))
        onCopy(clips.filter { ids.contains($0.id) })
        await moveToFront(items.map(\.id))
        await load()
    }

    /// All that was copied as `clips`. What is gone is left out, and when that is everything, ``problem`` says so. So
    /// are files whose disk doesn't answer in time, which a notice says. Nothing when the panel was closed meanwhile,
    /// unless `evenIfClosed`.
    private func contents(
        of clips: [Clip], evenIfClosed: Bool = false
    ) async -> [(id: Int64, content: Copied)] {
        let opening = opening
        func isOver() -> Bool { !evenIfClosed && (!isOpen || opening != self.opening) }
        // Writing the file anew can take seconds.
        store.interruptCleaning()
        var contents: [(id: Int64, content: Copied)] = []
        var isSilent = false
        do {
            var read: [(id: Int64, content: Copied)] = []
            var searches: [Int64: Task<[URL]?, Never>] = [:]
            for clip in clips {
                guard let content = try await store.content(clip.id) else { continue }
                read.append((clip.id, content))
                searches[clip.id] = search(content)
            }
            // All disks are asked at the same time.
            for (id, content) in read {
                let search = searches[id]
                let files = await search?.value
                if isOver() { return [] }
                if search == nil || files?.isEmpty == false {
                    contents.append((id, content))
                } else if files == nil {
                    isSilent = true
                } else {
                    setMissing(id, true)
                }
            }
        } catch {
            log(error)
            contents = []
        }
        if isOver() { return [] }
        if isSilent {
            paster.explain(contents.isEmpty ? .diskIsSilent : .filesLeftOut)
        } else if contents.isEmpty {
            fail(in: opening)
        }
        return contents
    }

    /// Finds the files of `content`, if it has any. The task gives nil when their disk doesn't answer in time.
    private func search(_ content: Copied) -> Task<[URL]?, Never>? {
        guard content.kind == .files else { return nil }
        return Task { [findFiles, mac = recorder.mac] in
            await mac.answer(within: FileFinder.answerTime) { await findFiles(content) }
        }
    }

    /// What was asked for is done, so nothing is said when only this fails.
    private func moveToFront(_ ids: [Int64]) async {
        do { try await store.touch(ids) } catch { log(error) }
    }

    // MARK: Looking at one

    private func look(at clip: Clip, by action: PanelAction, _ turn: PasteTurn) async {
        let opening = opening
        switch action {
        case .showHidden:
            do { try await reveal(clip.id) } catch {
                log(error)
                fail(in: opening)
            }
        case .copyImageText: await copyImageText(of: clip, turn)
        case .openLink: await openLink(clip)
        case .refreshPreview:
            let outcome = await refresh(clip.id)
            // It can take seconds, in which the user may have gone on to something else. A dialog has its own line.
            guard let outcome, outcome != .loaded, turn.number == paster.lastTurn, dialog == nil, problem == nil,
                clips.contains(where: { $0.id == clip.id })
            else { return }
            fail(outcome == .skipped ? .skippedLink : .noPreview, in: opening)
        case .showInFinder:
            guard let content = await contents(of: [clip]).first?.content else { return }
            showInFinder(await findFiles(content))
        case .quickLook: quickLook(clip)
        default: break
        }
    }

    private func copyImageText(of clip: Clip, _ turn: PasteTurn) async {
        let opening = opening
        var text = clip.imageText
        // This can take seconds, in which the user may have copied something else.
        if text == nil { text = await readImage(clip.id) }
        guard let text, !text.isEmpty else { return fail(in: opening) }
        let copied = Copied(kind: .text, text: text, forms: [ClipForm(plainText: text)], source: ClipSource())
        _ = await paster.copy([copied], plainText: true, in: turn)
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
        let opening = opening
        problem = nil
        do {
            try await body(store)
        } catch {
            log(error)
            fail(in: opening)
            return false
        }
        await load()
        return true
    }

    /// Says that what the user wanted wasn't done, unless that was in an `opening` that is over.
    func fail(_ problem: PanelProblem = .action, in opening: Int? = nil) {
        if isOpen, (opening ?? self.opening) == self.opening { self.problem = problem }
    }

    /// The errors of the store have codes only.
    func log(_ error: any Error, in function: StaticString = #function) {
        ClipFiles.logger.error(
            "The panel's \(function, privacy: .public) failed: \(String(describing: error), privacy: .public)")
    }
}
