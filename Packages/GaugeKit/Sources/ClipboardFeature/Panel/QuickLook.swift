import CoreGraphics
import Foundation
import Observation

/// Shows the item in focus large, in a ``QuickLookWindow``, and goes on with the arrow keys.
///
/// It writes no file. Texts and pictures come right from the store, and copied files are shown where they are.
@MainActor
@Observable
final class QuickLook {
    enum Content: Equatable {
        case loading
        /// The item is hidden, and nothing of it was read.
        case hidden
        /// Its files are being looked for, and that takes a while.
        case searching
        /// Its files can't be found.
        case gone
        /// Their disk doesn't answer.
        case silent
        /// It couldn't be read, or its picture is too large.
        case failed
        /// The text, or the beginning of a longer one.
        case text(String, isWhole: Bool)
        case picture(CGImage)
        /// Its color, as `#RRGGBB` or `#RRGGBBAA`.
        case color(String)
        case files([QuickLookFile])
    }

    /// The most characters it shows, if its lines are no longer than ``TextLimit`` allows.
    nonisolated static let limit = 200_000
    /// The longer side of a picture, in points of a Retina screen. A wider one is drawn a little larger than that.
    private static let side: CGFloat = 900

    /// The item that is shown; nil while it is closed.
    private(set) var clip: Clip?
    private(set) var content = Content.loading

    /// Runs when it opened, before anything was read.
    @ObservationIgnored var onOpen: () -> Void = {}
    /// Runs when it was closed.
    @ObservationIgnored var onClose: () -> Void = {}

    @ObservationIgnored private weak var model: PanelModel?
    @ObservationIgnored private let pictures: Thumbnails
    /// The item in focus that it knows of.
    @ObservationIgnored private var focused: Clip?
    /// The last reading. It is cancelled once it isn't needed any more.
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// Another number each time it opens.
    @ObservationIgnored private var opening = 0

    /// `pictures` makes those that are copied large.
    init(model: PanelModel, pictures: Thumbnails) {
        self.model = model
        self.pictures = pictures
    }

    /// Views hear of a change once it is there, see `ObservationRegistrar.store`.
    nonisolated func withMutation<Member, Result>(
        keyPath: KeyPath<QuickLook, Member>, _ change: () throws -> Result
    ) rethrows -> Result { try _$observationRegistrar.store(change, thenTellOf: keyPath, in: self) }

    var isOpen: Bool { clip != nil }

    /// Shows `clip`, and from then on whatever gets the focus.
    func show(_ clip: Clip) {
        guard let model, model.isOpen else { return }
        // VoiceOver can ask for one that isn't selected.
        if inFocus?.id != clip.id, !model.selection.contains(clip.id) {
            model.select(clip.id, extending: false, range: false)
        }
        // Whoever opened it: a paste that still waits would close the panel under it.
        model.interrupt()
        opening += 1
        focused = inFocus
        let wasOpen = isOpen
        load(clip)
        follow(opening)
        if !wasOpen { onOpen() }
    }

    func close() {
        guard isOpen else { return }
        opening += 1
        reading?.cancel()
        (clip, content, focused) = (nil, .loading, nil)
        Task { [pictures] in await pictures.forgetAll() }
        onClose()
    }

    private var inFocus: Clip? {
        guard let model, let id = model.selection.last else { return nil }
        return model.clips.first { $0.id == id }
    }

    private func follow(_ opening: Int) {
        guard isOpen, opening == self.opening else { return }
        let now = withObservationTracking {
            inFocus
        } onChange: { [weak self] in
            // It has its new value only after this.
            Task { @MainActor in self?.follow(opening) }
        }
        guard now != focused else { return }
        focused = now
        if let now { load(now) } else { close() }
    }

    // MARK: Reading

    private func load(_ clip: Clip) {
        guard let model else { return }
        reading?.cancel()
        self.clip = clip
        if model.isHidden(clip) {
            content = .hidden
            return
        }
        content = .loading
        reading = Task {
            let content = await read(clip, in: model)
            if !Task.isCancelled { self.content = content }
        }
    }

    private func read(_ clip: Clip, in model: PanelModel) async -> Content {
        if clip.kind == .image {
            // Before all cards: it is what the user looks at.
            let picture = await pictures.picture(clip.id, side: Self.side, scale: 2, date: .distantFuture)
            return picture.map(Content.picture) ?? .failed
        }
        let copied: Copied?
        do { copied = try await model.store.content(clip.id) } catch {
            model.log(error)
            return .failed
        }
        guard let copied, !Task.isCancelled else { return .failed }
        switch copied.kind {
        case .color: return .color(copied.text)
        case .files:
            let found = await find(copied, of: clip.id, in: model)
            if found.urls.isEmpty { return found.isOpen ? .silent : .gone }
            return .files(await Self.look(at: found.urls))
        case .text, .link, .image:
            let (text, isWhole) = await TextLimit.beginning(of: copied.text, most: Self.limit)
            return .text(text, isWhole: isWhole)
        }
    }

    /// The files of `copied`, as far as their disks answer. One that says nothing isn't waited for.
    private func find(_ copied: Copied, of id: Int64, in model: PanelModel) async -> FoundFiles {
        defer { model.files.forget() }
        let found = await model.files.files(
            of: [id: copied], isWanted: { _, _ in !Task.isCancelled },
            onSlow: { isSlow in if isSlow, !Task.isCancelled { content = .searching } })
        return found[id] ?? FoundFiles()
    }

    /// A slow disk can take its time, so a thread is used that nobody else waits for.
    private static func look(at files: [URL]) async -> [QuickLookFile] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: files.map(QuickLookFile.init))
            }
        }
    }
}
