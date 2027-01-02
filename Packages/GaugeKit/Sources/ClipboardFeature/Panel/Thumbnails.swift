import CoreGraphics
import Foundation

/// Small pictures for the cards, made away from the main thread and one at a time, as a large one needs much memory.
/// The last ones are kept.
actor Thumbnails {
    /// What became of a picture here.
    private enum Found {
        case nothing
        case picture(CGImage)
        /// One that Gauge doesn't open itself.
        case foreign
    }

    private let read: @Sendable (Int64) async -> Data?
    private let helper: PictureHelper
    /// Others can have the same, and take turns with this.
    private let queue: PictureQueue
    /// Whether the helper keeps what it makes for this.
    private let areKeptInHelper: Bool
    private var pictures: KeptPictures
    /// Those the helper makes, or is to make.
    private var helped: [UUID: Task<CGImage?, Never>] = [:]
    /// Another number each time something is forgotten.
    private var round = 0

    /// `read` gives the data of the picture that was copied as an item. `helper` makes those small that Gauge doesn't
    /// open itself. So many as `most` are kept. The helper keeps them too, unless they `areLarge`: few of those would
    /// push out all others there.
    init(
        helper: PictureHelper = PictureHelper(), queue: PictureQueue = PictureQueue(), most: Int = 60,
        areLarge: Bool = false, read: @escaping @Sendable (Int64) async -> Data?
    ) {
        (self.helper, self.queue, self.read) = (helper, queue, read)
        (pictures, areKeptInHelper) = (KeptPictures(most: most), !areLarge)
    }

    /// The pictures in `store`.
    init(
        store: ClipStore, helper: PictureHelper = PictureHelper(), queue: PictureQueue = PictureQueue(), most: Int = 60,
        areLarge: Bool = false
    ) {
        self.init(helper: helper, queue: queue, most: most, areLarge: areLarge) { id in
            guard let content = try? await store.content(id), content.kind == .image else { return nil }
            return content.forms.first?.data
        }
    }

    /// How many are kept now.
    var count: Int { pictures.count }

    /// The picture that was copied as `id`, its longer side at most `side` points. Nil when there is none, when it is
    /// too large, or when the task that asks was canceled. Of those that wait, the one with the latest `date` is next.
    func picture(_ id: Int64, side: CGFloat, scale: CGFloat, date: Date = .distantPast) async -> CGImage? {
        let pixels = (side * scale).rounded(.up)
        let size = PictureSize(room: CGSize(width: pixels, height: pixels), fills: false)
        return await make(PictureKey(name: .init(id: id, file: nil), size: size), date) { [read] in await read(id) }
    }

    /// The picture in `file`, which belongs to the item `id`, just large enough to fill `size` in points. One file
    /// never gets another picture.
    func picture(
        at file: URL, of id: Int64, covering size: CGSize, scale: CGFloat, date: Date = .distantPast
    ) async -> CGImage? {
        let pixels = CGSize(width: (size.width * scale).rounded(.up), height: (size.height * scale).rounded(.up))
        let key = PictureKey(name: .init(id: id, file: file), size: PictureSize(room: pixels, fills: true))
        return await make(key, date) { try? Data(contentsOf: file) }
    }

    // MARK: Forgetting

    /// Drops the pictures of `ids`, which were deleted.
    func forget(_ ids: Set<Int64>) {
        round += 1
        pictures.drop { ids.contains($0.name.id) }
    }

    /// Drops all, and ends what the helper does for them.
    func forgetAll() {
        round += 1
        pictures.drop { _ in true }
        for task in helped.values { task.cancel() }
    }

    // MARK: Making

    private func make(
        _ key: PictureKey, _ date: Date, from read: @escaping @Sendable () async -> Data?
    ) async -> CGImage? {
        if let picture = pictures.picture(key) { return picture }
        let round = round
        if let picture = await helper.kept(key) { return picture }
        guard await !helper.hasFailed(key.name) else { return nil }
        let picture: CGImage?
        // What takes long in the helper holds up none of the others.
        switch await queue.run(date, { await self.open(key, from: read) }) {
        case .nothing: return nil
        case .picture(let found): picture = found
        case .foreign:
            guard round == self.round else { return nil }
            picture = await help(key, date, from: read)
        }
        // What was forgotten meanwhile doesn't come back.
        if let picture, round == self.round { pictures.keep(picture, as: key) }
        return picture
    }

    private func open(_ key: PictureKey, from read: @Sendable () async -> Data?) async -> Found {
        // Another card may have wanted the same meanwhile.
        if let picture = pictures.picture(key) { return .picture(picture) }
        // A card that came and went while others were made needs none any more.
        guard !Task.isCancelled, let data = await read(), !Task.isCancelled else { return .nothing }
        switch CopiedPicture(data) {
        case .nothing: return .nothing
        case .safe(let source, let type) where PictureDecoder.isSmallEnough(source, type):
            return PictureDecoder.decode(source, key.size).map { .picture($0) } ?? .nothing
        case .safe, .foreign: return .foreign
        }
    }

    private func help(_ key: PictureKey, _ date: Date, from read: @escaping @Sendable () async -> Data?) async
        -> CGImage?
    {
        let task = Task { [helper, areKeptInHelper] in
            await helper.picture(key.name, key.size, date: date, isKept: areKeptInHelper, from: read)
        }
        let number = UUID()
        helped[number] = task
        defer { helped[number] = nil }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
