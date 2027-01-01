import CoreGraphics
import Foundation
import Observation

/// Shows the item in focus large, inside the panel, and goes on with the arrow keys. macOS's own Quick Look panel would
/// take the keyboard, and with it close this one.
///
/// It writes no file. Texts and pictures come right from the store, and copied files are shown where they are.
@MainActor
@Observable
final class QuickLook {
    enum Content: Equatable {
        case loading
        /// The item is hidden, and nothing of it was read.
        case hidden
        /// Its files can't be found.
        case gone
        /// It couldn't be read, or its picture is too large.
        case failed
        /// The text, or the first ``QuickLook/limit`` characters of a longer one.
        case text(String, isWhole: Bool)
        case picture(CGImage)
        /// Its color, as `#RRGGBB` or `#RRGGBBAA`.
        case color(String)
        case files([URL])
    }

    /// The most characters it shows. Laying out more keeps the Mac busy.
    nonisolated static let limit = 200_000
    /// The longer side of a picture, in points. None is wider here.
    private static let side: CGFloat = 900

    /// The item that is shown; nil while it is closed.
    private(set) var clip: Clip?
    private(set) var content = Content.loading

    /// Runs when it was closed.
    @ObservationIgnored var onClose: () -> Void = {}

    @ObservationIgnored private weak var model: PanelModel?
    @ObservationIgnored private let pictures: Thumbnails
    /// The item in focus that it knows of.
    @ObservationIgnored private var focused: Clip?
    /// The number of the last reading.
    @ObservationIgnored private var reading = 0
    /// Another number each time it opens.
    @ObservationIgnored private var opening = 0

    init(model: PanelModel) {
        self.model = model
        pictures = Thumbnails(store: model.store)
    }

    var isOpen: Bool { clip != nil }

    /// Shows `clip`, and from then on whatever gets the focus.
    func show(_ clip: Clip) {
        guard let model, model.isOpen else { return }
        // VoiceOver can ask for one that isn't selected.
        if inFocus?.id != clip.id, !model.selection.contains(clip.id) {
            model.select(clip.id, extending: false, range: false)
        }
        opening += 1
        focused = inFocus
        load(clip)
        follow(opening)
    }

    func close() {
        guard isOpen else { return }
        opening += 1
        reading += 1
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
        reading += 1
        self.clip = clip
        if model.isHidden(clip) {
            content = .hidden
            return
        }
        content = .loading
        Task { [reading] in
            let content = await read(clip, in: model)
            if reading == self.reading { self.content = content }
        }
    }

    private func read(_ clip: Clip, in model: PanelModel) async -> Content {
        if clip.kind == .image {
            return await pictures.picture(clip.id, side: Self.side, scale: 2).map(Content.picture) ?? .failed
        }
        let copied: Copied?
        do { copied = try await model.store.content(clip.id) } catch {
            model.log(error)
            return .failed
        }
        guard let copied else { return .failed }
        switch copied.kind {
        case .color: return .color(copied.text)
        case .files:
            let files = await model.findFiles(copied)
            return files.isEmpty ? .gone : .files(files)
        case .text, .link, .image:
            let text = copied.text.prefix(Self.limit)
            return .text(String(text), isWhole: text.endIndex == copied.text.endIndex)
        }
    }
}
