import AppKit
import Observation

/// What the panel shows, and what is selected in it. It knows no view and no window.
///
/// The list is read from the store, a part at a time and again after each change. Each reading has a number, and only
/// what the last one brings is shown, so a slow one never replaces a newer one.
@MainActor
@Observable
final class PanelModel {
    /// How many items are read at a time.
    static let pageSize = 100
    /// How long after the last key it searches.
    private static let typingPause: Duration = .milliseconds(80)

    /// The items that are loaded. A hidden one has nothing of its content, unless it is in ``revealed``.
    var clips: [Clip] = []
    /// How many there are, loaded or not.
    private(set) var total = 0
    private(set) var collections: [ClipCollection] = []

    /// The words in the search field.
    var search = "" { didSet { if search != oldValue { queryChanged(after: Self.typingPause) } } }
    var filter = ClipFilter.all { didSet { if filter != oldValue { queryChanged() } } }
    /// The one kind that is listed; nil for all.
    var kind: ClipKind? { didSet { if kind != oldValue { queryChanged() } } }

    /// What is selected, in the order it was chosen; the last one is in focus.
    var selection: [Int64] = []
    /// The hidden items whose text is shown until the panel closes.
    private(set) var revealed: Set<Int64> = []
    /// The items whose files are all gone. They can't be pasted or copied.
    private(set) var missing: Set<Int64> = []
    var dialog: PanelDialog? { didSet { if dialog != oldValue { dialogChanged() } } }
    /// What is typed in the ``dialog``.
    var form: DialogForm?
    /// What went wrong last; nil once it is right again, or the user does something else.
    var problem: PanelProblem? {
        didSet { if problem != nil, problem != .loading || isRetrying { failures = failures.advanced(by: 1) } }
    }
    /// Counts each ``problem`` that came of what the user did. The same one can come again before a view has seen that
    /// it was gone. The list is also read without the user, and that it can't be counts only after ``retry()``.
    private(set) var failures = 0
    private(set) var isOpen = false
    /// Whether the panel has the keyboard. Without it, what is selected is gray, as everywhere in macOS.
    var hasKeyboard = true
    /// Whether the store answered since it was opened, if only with a ``problem``. Until then there is nothing to show.
    private(set) var hasLoaded = false

    /// Closes the window. It has lost the keyboard when this returns: ⌘V would go there otherwise.
    @ObservationIgnored var closePanel: () -> Void = {}
    /// Adds items to the queue.
    @ObservationIgnored var addToQueue: ([Clip]) -> Void = { _ in }
    /// Gets the items that were just copied with ⌘C or the menu.
    @ObservationIgnored var onCopy: ([Clip]) -> Void = { _ in }
    /// Fetches the preview of a link again, and says what came of it; nil when there is nothing to say.
    @ObservationIgnored var refresh: (Int64) async -> PreviewLoader.Outcome? = { _ in nil }
    /// Gets an item whose text the user changed.
    @ObservationIgnored var wasEdited: (Clip) -> Void = { _ in }
    /// Gives the text in a picture, or nil when it finds none.
    @ObservationIgnored var readImage: (Int64) async -> String? = { _ in nil }
    @ObservationIgnored var showInFinder: ([URL]) -> Void = { _ in }
    @ObservationIgnored var quickLook: (Clip) -> Void = { _ in }
    /// Runs when a dialog opened or closed.
    @ObservationIgnored var onDialog: () -> Void = {}

    /// The keys that were held when the mouse button went down last. When a click ends, they may be up again.
    @ObservationIgnored var pressedKeys: NSEvent.ModifierFlags = []

    /// Finds the files of the items.
    @ObservationIgnored let files: FileLookup
    /// The paste or copy whose files are being looked for, with the turns of the first and the last press that asked
    /// for it.
    @ObservationIgnored var searching: Searching?

    @ObservationIgnored let drafts: EditDrafts
    @ObservationIgnored let store: ClipStore
    @ObservationIgnored let recorder: Recorder
    @ObservationIgnored let paster: Paster
    @ObservationIgnored let settings: ClipboardSettings
    @ObservationIgnored var openURL: (URL) -> Void

    /// The app that was in front when the panel was opened, or that came to the front while it stayed open.
    @ObservationIgnored var app: pid_t?
    /// A new number each time the panel opens, so what was begun before does nothing to it.
    @ObservationIgnored private(set) var opening = 0
    /// Whether something is being pasted, which goes on after the panel is closed.
    @ObservationIgnored var isPasting = false

    /// The number of the last reading.
    @ObservationIgnored private var reading = 0
    @ObservationIgnored var loading: Task<Void, Never>?
    /// The search that waits for the last key.
    @ObservationIgnored var typing: Task<Void, Never>?
    @ObservationIgnored private var listening: Task<Void, Never>?
    /// What ``clips`` are of; nil before the first reading of an opening.
    @ObservationIgnored private var shown: PanelQuery?
    /// Whether the list is to be read from its start, and not only what comes after it.
    @ObservationIgnored private var needsAll = true
    /// How many items are to be loaded.
    @ObservationIgnored private var limit = pageSize

    /// Whether the user wanted the list read again, until it was or couldn't be.
    @ObservationIgnored private var isRetrying = false

    /// Whether the next reading chooses what is selected: what is left of a paste, or the first.
    @ObservationIgnored var startsSelection = true
    /// What a stopped paste left.
    @ObservationIgnored var left: [Int64] = []
    /// What arrow keys and ⌘A are to do, which came before the list they are meant for.
    @ObservationIgnored var steps: [() -> Void] = []
    /// Whether the user selected, searched for or did something since it was opened.
    @ObservationIgnored var hasChosen = false
    /// Where a range begins.
    @ObservationIgnored var anchor: Int64?

    /// How often a dialog or Quick Look was opened, or a card dragged.
    @ObservationIgnored var interruptions = 0
    /// The items whose files were looked for, with the date they had then.
    @ObservationIgnored var lookedFor: [Int64: Date] = [:]
    /// The same for those that are looked for now, in whichever opening that began.
    @ObservationIgnored var beingLookedFor: [Int64: Date] = [:]

    init(
        store: ClipStore, recorder: Recorder, paster: Paster, settings: ClipboardSettings,
        openURL: @escaping (URL) -> Void
    ) {
        self.store = store
        drafts = EditDrafts(store: store)
        self.recorder = recorder
        self.paster = paster
        self.settings = settings
        self.openURL = openURL
        files = FileLookup(mac: recorder.mac)
    }

    /// Views hear of a change once it is there, see `ObservationRegistrar.store`.
    nonisolated func withMutation<Member, Result>(
        keyPath: KeyPath<PanelModel, Member>, _ change: () throws -> Result
    ) rethrows -> Result { try _$observationRegistrar.store(change, thenTellOf: keyPath, in: self) }

    private var query: PanelQuery { PanelQuery(filter: filter, kind: kind, search: search) }

    // MARK: Opening and closing

    /// Lists everything and selects the newest, or what a stopped paste left. To be called as the panel opens, with
    /// the app in front. Nothing of the last time is left when this returns, and keys can act at once; the task ends
    /// when the list is there. Until ``didClose()``, no cleaning keeps the store busy.
    @discardableResult
    func begin(from app: pid_t?) -> Task<Void, Never> {
        didClose()
        self.app = app
        opening += 1
        recorder.holdCleaning()
        (search, filter, kind) = ("", .all, nil)
        (clips, total, selection, hasLoaded) = ([], 0, [], false)
        (shown, needsAll, limit) = (nil, true, Self.pageSize)
        (startsSelection, hasChosen, lookedFor, steps) = (true, false, [:], [])
        isOpen = true
        listening = Task { [weak self, changes = store.changes()] in
            for await change in changes { await self?.follow(change) }
        }
        read()
        return Task { await loaded() }
    }

    /// Hides what was shown, and ends all that isn't needed any more. To be called however the panel closes.
    func didClose() {
        guard isOpen else { return }
        isOpen = false
        listening?.cancel()
        typing?.cancel()
        typing = nil
        reading += 1
        (dialog, problem, isRetrying) = (nil, nil, false)
        revealed = []
        clips = clips.map(presentable)
        if !isPasting { recorder.resumeCleaning() }
        endWaits()
    }

    // MARK: Hidden items

    /// Shows the content of `id` until the panel closes.
    func reveal(_ id: Int64) async throws {
        let opening = opening
        let clip = try await store.clip(id)
        guard let clip, isOpen, opening == self.opening else { return }
        revealed = revealed.union([id])
        clips = clips.map { $0.id == id ? clip : $0 }
    }

    // MARK: Loading

    /// Reads the next items, if there are more.
    func loadMore() async {
        // More than there are: they are on their way.
        if isOpen, clips.count < total, limit <= clips.count {
            limit = clips.count + Self.pageSize
            read()
        }
        await loaded()
    }

    /// Reads the list again, and waits until it is there.
    func load() async {
        guard isOpen else { return }
        needsAll = true
        read()
        await loaded()
    }

    /// The same because the user wants it, who is told if it fails again.
    func retry() async {
        isRetrying = isOpen
        await load()
    }

    /// Searches now if that still waits for the last key, and waits for what is being read.
    func settle() async {
        if typing != nil { await load() } else { await loaded() }
    }

    /// Before a key acts on what is selected: when that is still to be chosen, as right after typing, waits for it.
    /// False when the panel was closed meanwhile.
    func isReady() async -> Bool {
        let opening = opening
        // The user may go on typing while it waits.
        while awaitsSelection, opening == self.opening { await settle() }
        return isOpen && opening == self.opening
    }

    private func queryChanged(after pause: Duration = .zero) {
        guard isOpen else { return }
        // What is being read is of another list.
        reading += 1
        (needsAll, limit) = (true, Self.pageSize)
        (startsSelection, hasChosen, left, steps) = (true, true, [], [])
        typing?.cancel()
        typing = Task { [weak self, sleep = recorder.mac.sleep] in
            if pause > .zero { await sleep(pause) }
            guard !Task.isCancelled else { return }
            await self?.load()
        }
    }

    private func read() {
        typing?.cancel()
        typing = nil
        reading += 1
        loading = Task { [reading] in await read(as: reading) }
    }

    func loaded() async {
        while let task = loading {
            await task.value
            if loading == task { loading = nil }
        }
    }

    private func read(as number: Int) async {
        let (query, isAll) = (query, needsAll)
        do {
            try await store.open()
            var limit = limit
            // What is new in front pushes nothing out at the end.
            if isAll, query == shown {
                let count = try await store.count(query.filter, kind: query.kind, matching: query.search)
                limit = max(limit, clips.count + count - total)
            }
            if !left.isEmpty { limit = max(limit, try await store.depth(of: left)) }
            guard number == reading else { return }
            // By the last one that is listed, and not by how many are: late titles can change what a search finds.
            let part = try await store.clips(
                query.filter, kind: query.kind, matching: query.search, after: isAll ? nil : clips.last?.id,
                limit: isAll ? limit : limit - clips.count)
            let collections = try await store.collections()
            // Without that one, the list is about to be read from its start.
            guard number == reading, let part else { return }
            show(part.clips, of: query, isAll: isAll)
            // With more to come, the limit mustn't be out of reach.
            (total, self.limit) = (clips.count + part.left, part.left > 0 ? min(limit, clips.count) : limit)
            if self.collections != collections { self.collections = collections }
            if case .collection(let id) = filter, !collections.contains(where: { $0.id == id }) { filter = .all }
        } catch {
            guard number == reading else { return }
            log(error)
            (problem, hasLoaded) = (.loading, true)
            isRetrying = false
            limit = max(Self.pageSize, clips.count)
            // They aren't what was searched for.
            if shown != nil, query != shown { (clips, total) = ([], 0) }
            steps = []
            if startsSelection { selection = clips.first.map { [$0.id] } ?? [] }
        }
    }

    private func show(_ found: [Clip], of query: PanelQuery, isAll: Bool) {
        let old = clips
        let known = Set(isAll ? [] : old.map(\.id))
        let new = (isAll ? [] : old) + found.filter { !known.contains($0.id) }.map(presentable)
        if new != old { clips = new }
        let isOther = shown != nil && shown != query
        (shown, needsAll, hasLoaded, isRetrying) = (query, false, true, false)
        if problem == .loading { problem = nil }
        if startsSelection {
            let listed = Set(new.map(\.id))
            let kept = left.filter(listed.contains)
            selection = kept.isEmpty ? new.first.map { [$0.id] } ?? [] : kept
            (startsSelection, left, anchor) = (false, [], selection.last)
            let steps = steps
            for step in steps { step() }
            self.steps = []
        } else {
            // The neighbors in another list say nothing.
            repairSelection(from: isOther ? [] : old)
        }
        lookForFiles(of: new)
    }

    /// Takes what was deleted out of the list at once.
    func remove(_ ids: [Int64]) {
        let (old, gone) = (clips, Set(ids))
        clips = old.filter { !gone.contains($0.id) }
        total = total - old.count + clips.count
        missing = missing.subtracting(gone)
        revealed = revealed.subtracting(gone)
        repairSelection(from: old)
    }

    func setMissing(_ id: Int64, _ isMissing: Bool) {
        guard missing.contains(id) != isMissing else { return }
        missing = isMissing ? missing.union([id]) : missing.subtracting([id])
    }
}
