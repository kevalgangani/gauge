import Foundation

/// Looks for the files of items that are to be pasted or copied. Each item is looked for once, however often that is
/// asked for meanwhile. The search goes on when its disk was given up, and ends when nobody wants the item any more.
@MainActor
final class FileLookup {
    /// How long a disk can say nothing before nobody waits for it any more. It counts from its last answer, so a slow
    /// one that goes on answering is waited for. The whole has no limit: an item with many files could never be pasted
    /// then. It ends, as each file takes ``answerTime`` at most, and the user can end it sooner.
    static let answerTime: Duration = .seconds(2)
    /// After this long the user is told that files are being looked for. It counts from the press, see ``PressClock``.
    static let quietTime: Duration = .milliseconds(500)
    /// How often it is looked at how far they are.
    static let step: Duration = .milliseconds(250)

    /// The search for one item.
    private final class Search {
        let content: Copied
        let watch = FileWatch()
        /// What came of it; nil until it is done.
        var found: FoundFiles?
        /// Whether somebody had to be told to wait for it.
        var isSlow = false
        /// How often the disk had answered that wasn't waited for any longer, by its path.
        var givenUp: [String: Int] = [:]
        /// How many wait for it.
        var waits = 0
        var task: Task<Void, Never>?

        init(_ content: Copied) { self.content = content }

        /// Whether a disk it needs was given up and has said nothing since.
        var isSilent: Bool { found == nil && watch.answers.contains { givenUp[$0.key] == $0.value } }
        /// What is known by now.
        var known: FoundFiles { found ?? watch.known(of: content.forms.count) }
    }

    /// For how many steps each disk of a search has said nothing, and how often it had answered before.
    private typealias Silence = [String: (answers: Int, steps: Int)]

    /// Somebody who waits for some of them.
    @MainActor private struct Wait {
        var left: [Int64: Search]
        var found: [Int64: FoundFiles] = [:]
        private var silences: [Int64: Silence] = [:]
        private var steps = 0
        private let clock: PressClock

        init(for searches: [Int64: Search], _ clock: PressClock) { (left, self.clock) = (searches, clock) }

        /// Whether it took so long that the user is to be told. Never before the first step: a wait for a copy can have
        /// used up the time, and the notice would only flash for files that are found at once.
        var isLate: Bool { steps > 0 && clock.isLate(after: step * steps) }

        /// Takes out what is found, was given up or isn't wanted.
        mutating func settle(_ isWanted: (Int64, Bool) -> Bool) {
            for (id, search) in left {
                if search.found != nil || search.isSilent { found[id] = search.known }
                if found[id] != nil || !isWanted(id, isLate) { left[id] = nil }
            }
        }

        /// Notes which disks said nothing in the step that is over, and gives up one that hasn't for too long.
        mutating func endStep() {
            steps += 1
            for (id, search) in left {
                var silence: Silence = [:]
                for (disk, answers) in search.watch.answers {
                    let last = silences[id]?[disk] ?? (answers, 0)
                    let steps = last.answers == answers ? last.steps + 1 : 0
                    silence[disk] = (answers, steps)
                    if step * steps >= answerTime { search.givenUp[disk] = answers }
                }
                silences[id] = silence
            }
        }
    }

    /// Finds the files of an item, with nil for those that are gone, and tells how far it is.
    var find: @Sendable (Copied, FileWatch) async -> [URL?] = { await $0.foundFiles(telling: $1) }
    /// Gets what came of each search, also long after it was asked for.
    var onFound: (Int64, FoundFiles) -> Void = { _, _ in }

    private let mac: Mac
    /// Those that go on, by item, and the slow ones that are kept until ``forget()``.
    private var searches: [Int64: Search] = [:]
    /// Wakes those who wait. True when a step is over.
    private var waiting: [Int: AsyncStream<Bool>.Continuation] = [:]
    private var lastWait = 0

    init(mac: Mac) { self.mac = mac }

    /// Whether no search goes on.
    var isIdle: Bool { !searches.values.contains { $0.found == nil } }

    /// The files of `items`. One whose disk says nothing for ``answerTime`` has files that are
    /// ``FoundFiles/File/unknown``. One that isn't wanted any more is missing, as are all when the task is canceled.
    ///
    /// `isWanted` is asked about each now and then, and at ``wake()``, with whether the user was told to wait. `onSlow`
    /// gets true when they have to be told, and then false at the end. `clock` has how long they have waited before.
    func files(
        of items: [Int64: Copied], clock: PressClock = PressClock(), isWanted: (Int64, Bool) -> Bool,
        onSlow: (Bool) -> Void
    ) async -> [Int64: FoundFiles] {
        var wait = Wait(
            for: Dictionary(uniqueKeysWithValues: items.map { ($0, search(for: $1, as: $0)) }), clock)
        let (wakes, wake) = AsyncStream.makeStream(of: Bool.self)
        let asked = wait.left
        let number = join(asked, wake)
        var isTold = false
        var ticking: Task<Void, Never>?
        let began = mac.now()
        defer {
            clock.addSearch(began.duration(to: mac.now()))
            ticking?.cancel()
            leave(asked, number, found: wait.found)
            if isTold { onSlow(false) }
        }
        var next = wakes.makeAsyncIterator()
        while true {
            wait.settle(isWanted)
            if wait.left.isEmpty { return wait.found }
            if wait.isLate {
                for search in wait.left.values { search.isSlow = true }
                if !isTold { onSlow(true) }
                isTold = true
            }
            if ticking == nil { ticking = tick(wake) }
            guard let isStep = await next.next(), !Task.isCancelled else { return [:] }
            if isStep {
                ticking = nil
                wait.endStep()
            }
        }
    }

    /// Notes somebody who waits for `searches`, and gives a number for ``leave(_:_:found:)``.
    private func join(_ searches: [Int64: Search], _ wake: AsyncStream<Bool>.Continuation) -> Int {
        for search in searches.values { search.waits += 1 }
        lastWait += 1
        waiting[lastWait] = wake
        return lastWait
    }

    private func leave(_ searches: [Int64: Search], _ number: Int, found: [Int64: FoundFiles]) {
        waiting[number] = nil
        for (id, search) in searches {
            search.waits -= 1
            // One that was given up can still be found, for the next time.
            if found[id] == nil { drop(id, search) }
        }
    }

    /// Has those who wait look whether that is still wanted.
    func wake() { for wake in waiting.values { wake.yield(false) } }

    /// Drops what was kept of slow searches, so files are looked for anew the next time.
    func forget() { searches = searches.filter { $0.value.found == nil } }

    /// Ends the searches for all other items that nobody waits for. For when their files are of no use.
    func keep(only ids: Set<Int64>) { for (id, search) in searches where !ids.contains(id) { drop(id, search) } }

    /// Ends `search` if it goes on and nobody waits for it. Its disk has time for others then.
    private func drop(_ id: Int64, _ search: Search) {
        guard search.waits == 0, search.found == nil else { return }
        search.task?.cancel()
        if searches[id] === search { searches[id] = nil }
    }

    private func tick(_ wake: AsyncStream<Bool>.Continuation) -> Task<Void, Never> {
        Task { [mac] in
            await mac.sleep(Self.step)
            wake.yield(true)
        }
    }

    /// The search for `content` that goes on, or a new one.
    private func search(for content: Copied, as id: Int64) -> Search {
        if let search = searches[id], search.content.forms == content.forms { return search }
        let search = Search(content)
        searches[id] = search
        search.task = Task { [find] in
            let found = FoundFiles(await find(content, search.watch))
            // It doesn't know what it didn't wait for.
            guard !Task.isCancelled else { return }
            search.found = found
            // A quick one is done again, as files can go meanwhile. A slow one isn't, or it might never end.
            if !search.isSlow || waiting.isEmpty, searches[id] === search { searches[id] = nil }
            onFound(id, found)
            wake()
        }
        return search
    }
}

extension Copied {
    /// Its files, with nil for those that are gone.
    func foundFiles(telling watch: FileWatch = FileWatch()) async -> [URL?] {
        await FileFinder.shared.files(of: forms.map(\.data), telling: watch)
    }
}
