import CoreGraphics
import Foundation
import ImageIO

/// Small pictures for the cards, made away from the main thread and one at a time, as a large one needs much memory.
/// The last sixty are kept.
actor Thumbnails {
    private enum Source: Hashable {
        case clip(Int64)
        case file(URL)
    }

    private struct Key: Hashable {
        let source: Source
        let pixels: CGSize
    }

    private static let limit = 60

    private let read: @Sendable (Int64) async -> Data?
    private var pictures: [Key: CGImage] = [:]
    /// The keys of ``pictures``, the one used last at the end.
    private var order: [Key] = []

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

    /// The picture that was copied as `id`, its longer side at most `side` points. Nil when there is none, or when
    /// the task that asks was canceled.
    func picture(_ id: Int64, side: CGFloat, scale: CGFloat) async -> CGImage? {
        let pixels = (side * scale).rounded(.up)
        let key = Key(source: .clip(id), pixels: CGSize(width: pixels, height: pixels))
        if let picture = kept(key) { return picture }
        // A card that came and went while others were made needs none any more.
        guard !Task.isCancelled, let data = await read(id), !Task.isCancelled else { return nil }
        return keep(Self.source(data).flatMap { Self.decode($0, longest: pixels) }, as: key)
    }

    /// The picture in `file`, just large enough to fill `size` in points. One file never gets another picture.
    func picture(at file: URL, covering size: CGSize, scale: CGFloat) async -> CGImage? {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let key = Key(source: .file(file), pixels: pixels)
        if let picture = kept(key) { return picture }
        guard !Task.isCancelled, let data = try? Data(contentsOf: file), let source = Self.source(data),
            let whole = Self.size(of: source)
        else { return nil }
        let factor = max(pixels.width / whole.width, pixels.height / whole.height)
        // A very long one isn't made large to fill it.
        let longest = min(max(whole.width, whole.height) * factor, max(pixels.width, pixels.height) * 3)
        return keep(Self.decode(source, longest: longest.rounded(.up)), as: key)
    }

    // MARK: Keeping

    private func kept(_ key: Key) -> CGImage? {
        guard let picture = pictures[key] else { return nil }
        order.removeAll { $0 == key }
        order.append(key)
        return picture
    }

    private func keep(_ picture: CGImage?, as key: Key) -> CGImage? {
        guard let picture else { return nil }
        // Another card may have asked for the same meanwhile.
        if pictures.updateValue(picture, forKey: key) == nil { order.append(key) }
        if order.count > Self.limit { pictures[order.removeFirst()] = nil }
        return picture
    }

    // MARK: Decoding

    private static func source(_ data: Data) -> CGImageSource? {
        CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    private static func size(of source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double,
            let height = properties[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0
        else { return nil }
        return CGSize(width: width, height: height)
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
