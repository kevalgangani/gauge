import CoreGraphics
import Foundation
import ImageIO

/// Small pictures for the cards, made away from the main thread and one at a time, as a large one needs much memory.
/// The last sixty are kept.
actor Thumbnails {
    private struct Key: Hashable {
        let id: Int64
        /// Nil for what was copied itself.
        let file: URL?
        let pixels: CGSize
    }

    private static let limit = 60
    /// How many pixels a picture may have that ImageIO makes small a part at a time, which takes some 20 MB. Three 6K
    /// screens side by side have 61 million.
    private static let mostInParts = 250e6
    /// The same for one it first decodes whole, which takes 4 or 8 bytes for each pixel: about 240 MB at most.
    private static let mostWhole = 30e6
    private static let inParts: Set<String> = [
        "public.jpeg", "public.png", "public.tiff", "com.microsoft.bmp", "public.heic", "public.heif", "public.avif",
        "public.jpeg-2000",
    ]

    private let read: @Sendable (Int64) async -> Data?
    private var pictures: [Key: CGImage] = [:]
    /// The keys of ``pictures``, the one used last at the end.
    private var order: [Key] = []
    private var isBusy = false
    /// Those who wait for their turn.
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// Another number each time something is forgotten.
    private var round = 0

    /// `read` gives the data of the picture that was copied as an item.
    init(read: @escaping @Sendable (Int64) async -> Data?) { self.read = read }

    /// The pictures in `store`.
    init(store: ClipStore) {
        self.init { id in
            guard let content = try? await store.content(id), content.kind == .image else { return nil }
            return content.forms.first?.data
        }
    }

    /// How many are kept now.
    var count: Int { pictures.count }

    /// The picture that was copied as `id`, its longer side at most `side` points. Nil when there is none, when it is
    /// too large, or when the task that asks was canceled.
    func picture(_ id: Int64, side: CGFloat, scale: CGFloat) async -> CGImage? {
        let pixels = (side * scale).rounded(.up)
        let key = Key(id: id, file: nil, pixels: CGSize(width: pixels, height: pixels))
        return await make(key, from: { [read] in await read(id) }, longest: { _ in pixels })
    }

    /// The picture in `file`, which belongs to the item `id`, just large enough to fill `size` in points. One file
    /// never gets another picture.
    func picture(at file: URL, of id: Int64, covering size: CGSize, scale: CGFloat) async -> CGImage? {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let key = Key(id: id, file: file, pixels: pixels)
        return await make(
            key, from: { try? Data(contentsOf: file) },
            longest: { whole in
                let factor = max(pixels.width / whole.width, pixels.height / whole.height)
                // A very long one isn't made large to fill it.
                return min(max(whole.width, whole.height) * factor, max(pixels.width, pixels.height) * 3).rounded(.up)
            })
    }

    // MARK: Forgetting

    /// Drops the pictures of `ids`, which were deleted.
    func forget(_ ids: Set<Int64>) {
        round += 1
        order.removeAll { ids.contains($0.id) }
        pictures = pictures.filter { !ids.contains($0.key.id) }
    }

    func forgetAll() {
        round += 1
        (order, pictures) = ([], [:])
    }

    // MARK: Making

    private func make(
        _ key: Key, from read: () async -> Data?, longest: (CGSize) -> CGFloat
    ) async -> CGImage? {
        if let picture = kept(key) { return picture }
        await begin()
        defer { end() }
        // Another card may have wanted the same meanwhile.
        if let picture = kept(key) { return picture }
        let round = round
        // A card that came and went while others were made needs none any more.
        guard !Task.isCancelled, let data = await read(), !Task.isCancelled, let source = Self.source(data),
            let size = Self.decodableSize(of: source), let picture = Self.decode(source, longest: longest(size))
        else { return nil }
        // What was forgotten meanwhile doesn't come back.
        if round == self.round { keep(picture, as: key) }
        return picture
    }

    /// Waits until no other picture is being read or made.
    private func begin() async {
        if isBusy { await withCheckedContinuation { waiting.append($0) } }
        isBusy = true
    }

    /// Lets the next one begin, which stays busy, so none gets between.
    private func end() {
        if waiting.isEmpty { isBusy = false } else { waiting.removeFirst().resume() }
    }

    // MARK: Keeping

    private func kept(_ key: Key) -> CGImage? {
        guard let picture = pictures[key] else { return nil }
        order.removeAll { $0 == key }
        order.append(key)
        return picture
    }

    private func keep(_ picture: CGImage, as key: Key) {
        pictures[key] = picture
        order.append(key)
        if order.count > Self.limit { pictures[order.removeFirst()] = nil }
    }

    // MARK: Decoding

    private static func source(_ data: Data) -> CGImageSource? {
        CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    /// The size of the picture, which is read without decoding it; nil when it is too large.
    private static func decodableSize(of source: CGImageSource) -> CGSize? {
        guard let type = CGImageSourceGetType(source) as String?,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double,
            let height = properties[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0
        else { return nil }
        let size = CGSize(width: width, height: height)
        let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any]
        let isInterlaced = (png?[kCGImagePropertyPNGInterlaceType] as? Int ?? 0) != 0
        return canDecode(type, size, isInterlaced: isInterlaced) ? size : nil
    }

    /// Whether making a picture of `size` small takes little enough memory. A tiny file can hold a huge one.
    static func canDecode(_ type: String, _ size: CGSize, isInterlaced: Bool) -> Bool {
        size.width * size.height <= (inParts.contains(type) && !isInterlaced ? mostInParts : mostWhole)
    }

    /// The picture, upright and never larger than it is.
    private static func decode(_ source: CGImageSource, longest: CGFloat) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longest, kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
