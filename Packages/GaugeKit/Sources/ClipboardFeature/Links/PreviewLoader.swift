import Foundation
import SQLiteKit

/// Loads the previews of links that were copied, two at a time, and saves them.
///
/// It does so only while the tool and its previews are on, and never for an item that is hidden or from an app that
/// is never saved. An item that is deleted, hidden or edited while its page loads gets nothing.
@MainActor
final class PreviewLoader {
    /// What came of a link, for the user who asked for it.
    enum Outcome {
        case loaded
        /// Gauge doesn't open such a link.
        case skipped
        /// The site refused, or had nothing to show, or there is no network. An older preview stays.
        case nothing
    }

    /// One link that is loaded or waits for its turn.
    @MainActor private final class Job {
        let id: Int64
        /// The whole of it. It tells whether the item was edited.
        let address: String
        let isRefresh: Bool
        var task: Task<Void, Never>?
        /// Nil when it was stopped, or the item isn't the same any more.
        var outcome: Outcome?
        private var isDone = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        init(_ link: ClipStore.Link, isRefresh: Bool) {
            (id, address) = (link.clip.id, link.address)
            self.isRefresh = isRefresh
        }

        func end() {
            isDone = true
            for caller in waiting { caller.resume() }
            waiting = []
        }

        func wait() async {
            guard !isDone else { return }
            await withCheckedContinuation { waiting.append($0) }
        }
    }

    /// What was found out about a link so far.
    @MainActor private final class Findings {
        var page = PageFetcher.Result.failed
        var title: String?
        var image: Data?
        var icon: Data?
        /// Whether the policy refused an address, so that nothing more is asked.
        var isRefused = false
        /// Whether a picture couldn't be had for want of a network.
        var isOffline = false
        /// Whether there may be a picture, or more of the page, that couldn't be had.
        var hasMissed = false

        /// Whether the site gave anything to show this time.
        var hasCome: Bool {
            guard case .page = page else { return false }
            return title != nil || image != nil || icon != nil
        }
    }

    private static let mostAtOnce = 2
    /// With more than these waiting, the newest comes first.
    private static let fewWaiting = 4
    private static let mostTries = 3
    /// How long the requests for a link may take in all.
    private static let timeLimit: Duration = .seconds(15)
    private static let iconWidth = 128

    private let store: ClipStore
    private let settings: ClipboardSettings
    private let fetcher: PageFetcher
    private let sleep: @Sendable (Duration) async -> Void

    /// In the order they were copied.
    private var waiting: [Job] = []
    private var running: [Job] = []
    /// How many calls are under way. Each ends after all that it saves.
    private var calls = 0
    /// How many wait in ``stop()`` for that to be none. Until then nothing begins.
    private var stopping: [CheckedContinuation<Void, Never>] = []

    /// `sleep` ends early when its task is cancelled.
    init(
        store: ClipStore, settings: ClipboardSettings, fetcher: PageFetcher,
        sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.store = store
        self.settings = settings
        self.fetcher = fetcher
        self.sleep = sleep
    }

    // MARK: Calls

    /// Loads the preview of `clip`, which was just saved, unless it has one from before. `isSkipped` says that it
    /// looks like a secret or came from an app on the list. Returns when it is saved.
    func load(_ clip: Clip, isSkipped: Bool) async {
        guard isOn, clip.kind == .link else { return }
        await counted {
            if isSkipped || mustSkip(clip) {
                await saving { try await $0.skipPreview(clip.id) }
            } else if clip.preview == nil, let link = await link(of: clip), isOn {
                await run(add(link))
            }
        }
    }

    /// Loads the preview of `id` once more. The old one stays until there is a new one, also when that fails. A link
    /// that was skipped stays so. Nil when it was stopped, or there is no such link.
    @discardableResult
    func refresh(_ id: Int64) async -> Outcome? {
        guard isOn else { return nil }
        var outcome: Outcome?
        await counted {
            guard let link = await link(id), isOn else { return }
            guard link.clip.preview?.state != .skipped else {
                outcome = .skipped
                return
            }
            let job = add(link, isRefresh: true)
            await run(job)
            outcome = job.outcome
        }
        return outcome
    }

    /// Tries those again that had no network or were interrupted. For when the panel opens, which mustn't wait for it.
    func retryWaiting() async {
        guard isOn else { return }
        await counted {
            guard let links = await saving({ try await $0.linksToRetry() }), isOn else { return }
            for job in links.map({ add($0) }) { await job.wait() }
        }
    }

    /// Ends all requests, and returns when nothing of them can be saved any more. What was under way is tried again
    /// with ``retryWaiting()``. To turn previews off, change the setting, call this, and then
    /// ``ClipStore/deletePreviews()``.
    func stop() async {
        guard calls > 0 else { return }
        await withCheckedContinuation { continuation in
            stopping.append(continuation)
            for job in waiting { job.end() }
            waiting = []
            for job in running { job.task?.cancel() }
        }
    }

    private func counted(_ body: () async -> Void) async {
        calls += 1
        await body()
        calls -= 1
        guard calls == 0 else { return }
        for caller in stopping { caller.resume() }
        stopping = []
    }

    private var isOn: Bool { settings.isEnabled && settings.linkPreviews && stopping.isEmpty }

    private func mustSkip(_ clip: Clip) -> Bool {
        clip.isSecret || IgnoreRules(apps: Set(settings.skippedApps)).skips(clip.source)
    }

    // MARK: Taking turns

    /// Puts `link` at the end, if it isn't there or loaded already.
    private func add(_ link: ClipStore.Link, isRefresh: Bool = false) -> Job {
        if let job = (running + waiting).first(where: { $0.id == link.clip.id && $0.address == link.address }) {
            return job
        }
        let job = Job(link, isRefresh: isRefresh)
        waiting.append(job)
        startNext()
        return job
    }

    /// Shows that `job` waits, if there is nothing else to show, and waits for it.
    private func run(_ job: Job) async {
        await saving { try await $0.markWaiting(job.id) }
        await job.wait()
    }

    private func startNext() {
        while running.count < Self.mostAtOnce, !waiting.isEmpty {
            let job = waiting.count > Self.fewWaiting ? waiting.removeLast() : waiting.removeFirst()
            running.append(job)
            job.task = Task {
                await load(job)
                running.removeAll { $0 === job }
                job.end()
                startNext()
            }
        }
    }

    // MARK: Loading

    private func load(_ job: Job) async {
        guard let link = await link(job.id), link.address == job.address, isGoing else { return }
        let old = link.clip.preview
        guard job.isRefresh ? old?.state != .skipped : old == nil || old?.state == .waiting else { return }
        guard !mustSkip(link.clip) else {
            job.outcome = .skipped
            return await saving { try await $0.skipPreview(job.id) } ?? ()
        }
        let findings = Findings()
        // From a try that got the page but not its picture.
        if old?.state == .waiting { findings.title = old?.title }
        if let url = URL(string: link.address) { await limited { await self.ask(url, findings) } }
        guard isGoing else { return }
        let new = preview(of: link, findings, tries: job.isRefresh ? 1 : (old?.tries ?? 0) + 1)
        // One that is worse than what is there is no reason to lose that.
        if let old, [.ready, .noImage].contains(old.state),
            findings.hasMissed || ![.ready, .noImage].contains(new.state)
        {
            job.outcome = new.state == .skipped ? .skipped : .nothing
            return
        }
        await saving { try await $0.setPreview(new, image: findings.image, icon: findings.icon, of: link) }
        // It may have been deleted, hidden or edited meanwhile.
        guard let now = await self.link(job.id), now.clip.preview?.state == new.state else { return }
        job.outcome = new.state == .skipped ? .skipped : findings.hasCome ? .loaded : .nothing
    }

    /// Whether the work under way is still wanted.
    private var isGoing: Bool { isOn && !Task.isCancelled }

    /// Runs `body`, and cancels it when its time is over.
    private func limited(_ body: @escaping @MainActor () async -> Void) async {
        let work = Task { await body() }
        let timer = Task { [sleep] in
            await sleep(Self.timeLimit)
            work.cancel()
        }
        await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
        timer.cancel()
    }

    /// Asks for the page, its pictures until one can be used, and without one its icon. Nothing more is asked once the
    /// policy refused an address.
    private func ask(_ url: URL, _ findings: Findings) async {
        findings.page = await fetcher.page(url)
        guard case .page(let tags, _) = findings.page else { return }
        findings.title = tags.title ?? findings.title
        for image in tags.images where !findings.isRefused && findings.image == nil && !Task.isCancelled {
            findings.image = await picture(image, PageFetcher.pictureLimit, width: 900, findings)
        }
        // A page that broke off can have had more, unless both were there by then.
        findings.hasMissed =
            findings.image == nil && !(tags.isWhole && tags.images.isEmpty) || !tags.isWhole && tags.title == nil
        guard findings.image == nil else { return }
        let isOffline = findings.isOffline
        for icon in tags.icons where !findings.isRefused && findings.icon == nil && !Task.isCancelled {
            findings.icon = await picture(icon, PageFetcher.iconLimit, width: Self.iconWidth, findings)
        }
        // A missing icon is no reason to try again.
        findings.isOffline = isOffline
    }

    private func picture(_ url: URL, _ limit: Int, width: Int, _ findings: Findings) async -> Data? {
        switch await fetcher.picture(url, limit: limit) {
        case .data(let data): return await Self.small(data, width: width)
        case .policyRefused: findings.isRefused = true
        case .offline: findings.isOffline = true
        case .failed: break
        }
        return nil
    }

    /// Away from the main thread, as it takes a while.
    private static func small(_ data: Data, width: Int) async -> Data? {
        await Task.detached(priority: .utility) { PreviewPictures.small(data, width: width) }.value
    }

    private func preview(of link: ClipStore.Link, _ findings: Findings, tries: Int) -> LinkPreview {
        let canTry = tries < Self.mostTries
        let state: LinkPreview.State =
            switch findings.page {
            case _ where findings.image != nil: .ready
            case .policyRefused: .skipped
            case .offline where canTry: .waiting
            // An earlier try can have got the title.
            case .offline, .failed: findings.title == nil ? .unreachable : .noImage
            case .page: findings.isOffline && canTry ? .waiting : .noImage
            }
        return LinkPreview(state: state, title: state == .skipped ? nil : findings.title, site: link.site, tries: tries)
    }

    // MARK: The store

    private func link(_ id: Int64) async -> ClipStore.Link? { await saving { try await $0.link(id) } ?? nil }

    /// Only a long link is read from the store, so the others keep the order in which they were copied.
    private func link(of clip: Clip) async -> ClipStore.Link? {
        if let link = ClipStore.Link(whole: clip) { return link }
        return await link(clip.id)
    }

    @discardableResult
    private func saving<Value: Sendable>(_ body: (ClipStore) async throws -> Value) async -> Value? {
        do {
            return try await body(store)
        } catch {
            // It has codes only.
            ClipFiles.logger.error("Couldn't save a preview: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

/// What the loader needs of the store. Each is one step, so an item can't change in the middle of it.
extension ClipStore {
    /// An item that is a link.
    struct Link: Sendable {
        let clip: Clip
        /// The whole of it, as it was copied.
        let address: String

        init(clip: Clip, address: String) { (self.clip, self.address) = (clip, address) }

        /// Nil when `clip` has only the start of it.
        init?(whole clip: Clip) {
            guard clip.characterCount <= Clip.excerptLimit else { return nil }
            self.init(clip: clip, address: clip.excerpt)
        }

        /// The host as it is shown on the card.
        var site: String {
            let host = URL(string: address)?.host(percentEncoded: false)?.lowercased() ?? ""
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
    }

    /// The link `id`; nil when it was deleted or is something else by now.
    func link(_ id: Int64) throws -> Link? {
        guard let clip = try clip(id), clip.kind == .link else { return nil }
        return try Link(whole: clip) ?? content(id).map { Link(clip: clip, address: $0.text) }
    }

    /// The links that are still to be loaded, the oldest first.
    func linksToRetry() throws -> [Link] {
        let ids = try reading { database in
            try database.rows(
                // not a text: SQL
                "\(Self.selectClips) WHERE state = ? ORDER BY position", LinkPreview.State.waiting.rawValue,
                read: Self.clip(from:)
            ).map(\.id)
        }
        // One whose text can't be read is no reason to leave the others.
        return ids.compactMap { try? link($0) }
    }

    /// Says that the link `id` is still to be loaded, if it has no preview.
    func markWaiting(_ id: Int64) throws {
        guard let link = try link(id), link.clip.preview == nil else { return }
        try setPreview(LinkPreview(state: .waiting, site: link.site, tries: 0), image: nil, icon: nil, id)
    }

    /// Says that the link `id` is never loaded, and deletes what is there of its page.
    func skipPreview(_ id: Int64) throws {
        guard let link = try link(id), link.clip.preview?.state != .skipped else { return }
        try setPreview(LinkPreview(state: .skipped, site: link.site, tries: 0), image: nil, icon: nil, id)
    }

    /// Saves what `link` leads to, unless it was deleted, hidden or edited since.
    func setPreview(_ preview: LinkPreview, image: Data?, icon: Data?, of link: Link) throws {
        guard let now = try self.link(link.clip.id), now.address == link.address, !now.clip.isSecret else { return }
        try setPreview(preview, image: image, icon: icon, link.clip.id)
    }
}
