import Foundation
import Observation

/// Has the previews of copied links loaded while the user wants them, and deletes them when not.
///
/// Turning them off ends all requests first and deletes then, so nothing arrives later. Turned on again before that is
/// done, they wait for it: what was copied until then stays without a preview, and what is copied from then on is
/// loaded once. Turning the tool off ends the requests too, but keeps the previews.
@MainActor
final class LinkPreviews {
    private let store: ClipStore
    private let settings: ClipboardSettings
    private let loader: PreviewLoader

    private var isFollowing = false
    /// Whether Gauge quits, and nothing new begins.
    private var isEnding = false
    /// Whether links were loaded when it last looked.
    private var wasLoading = false
    /// Whether the setting was on when it last looked.
    private var hadPreviews = false
    /// Whether it looked for what is left from before, since it was made.
    private var hasLooked = false
    /// A new number each time previews are turned off. What was copied before isn't loaded after that.
    private var turn = 0
    /// Whether requests are to be ended, and previews to be deleted, as soon as possible. Until then nothing new
    /// begins. A deletion that fails, or has to wait for the tool to be on, is noted in the settings.
    private var (owesStop, isToDelete) = (false, false)
    /// Does both.
    private var ending: Task<Void, Never>?

    init(store: ClipStore, settings: ClipboardSettings, loader: PreviewLoader) {
        self.store = store
        self.settings = settings
        self.loader = loader
    }

    /// One that asks the sites themselves. `helper` opens what Gauge doesn't.
    convenience init(store: ClipStore, settings: ClipboardSettings, helper: PictureHelper) {
        let policy = LinkPolicy { await HostLookup.addresses(of: $0) }
        let loader = PreviewLoader(
            store: store, settings: settings, fetcher: PageFetcher(policy: policy),
            small: { await helper.preview(of: $0, width: $1) })
        self.init(store: store, settings: settings, loader: loader)
    }

    // MARK: Following the settings

    /// Ends what the settings no longer allow. It follows them by itself from the first time on.
    func apply() {
        guard !isEnding else { return }
        if !isFollowing {
            isFollowing = true
            follow()
        }
        let isLoading = settings.isEnabled && settings.linkPreviews
        if wasLoading, !isLoading { owesStop = true }
        wasLoading = isLoading
        if hadPreviews, !settings.linkPreviews {
            settings.owesPreviewDeletion = true
            turn += 1
        }
        hadPreviews = settings.linkPreviews
        // While the tool is off, its files are left alone.
        if settings.isEnabled {
            // Gauge may have quit before anything was noted.
            if settings.owesPreviewDeletion || !hasLooked && !settings.linkPreviews { isToDelete = true }
            hasLooked = true
        }
        end()
    }

    private func follow() {
        withObservationTracking {
            _ = (settings.isEnabled, settings.linkPreviews)
        } onChange: { [weak self] in
            // It is called before the change.
            Task { @MainActor in
                self?.follow()
                self?.apply()
            }
        }
    }

    /// Begins with what is owed, if that isn't under way.
    private func end() {
        guard owesStop || isToDelete, ending == nil else { return }
        ending = Task {
            // More can come while it works.
            while owesStop || isToDelete {
                if owesStop {
                    owesStop = false
                    await loader.stop()
                } else {
                    isToDelete = false
                    // One that failed is for the next time anything is asked of it.
                    settings.owesPreviewDeletion = await !deleteAll()
                }
            }
            ending = nil
        }
    }

    private func deleteAll() async -> Bool {
        do {
            try await store.open()
            try await store.deletePreviews()
            return true
        } catch {
            log(error)
            return false
        }
    }

    /// Waits until nothing from before the last change is left. False when something couldn't be deleted.
    private func settle() async -> Bool {
        while let ending { await ending.value }
        return !settings.owesPreviewDeletion
    }

    // MARK: Loading

    /// Loads the preview of `clip`, which was just saved, if it is a link.
    func load(_ clip: Clip) {
        apply()
        guard !isEnding, settings.linkPreviews, clip.kind == .link else { return }
        Task { [turn] in
            guard await settle(), turn == self.turn else { return }
            if settings.isEnabled, !isEnding { return await loader.load(clip, isSkipped: clip.isSecret) }
            // The tool was turned off right after the copy. It is loaded when that is on and the panel opens.
            do { try await store.markWaiting(clip.id) } catch { log(error) }
        }
    }

    /// Tries those again that had no network or were interrupted. For when the panel is open.
    func retryWaiting() {
        apply()
        Task { if await settle(), !isEnding { await loader.retryWaiting() } }
    }

    /// Loads the preview of `id` once more, and returns what came of it when that is done.
    @discardableResult
    func refresh(_ id: Int64) async -> PreviewLoader.Outcome? {
        apply()
        return await settle() && !isEnding ? await loader.refresh(id) : nil
    }

    /// Ends all requests, and returns when nothing is saved any more. For when Gauge quits.
    func flush() async {
        isEnding = true
        owesStop = true
        end()
        _ = await settle()
    }

    /// The errors of the store have codes only.
    private func log(_ error: any Error) {
        ClipFiles.logger.error("Couldn't change the previews: \(String(describing: error), privacy: .public)")
    }
}
