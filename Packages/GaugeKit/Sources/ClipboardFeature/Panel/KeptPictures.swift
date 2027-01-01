import CoreGraphics

/// What a small picture is made of, and how large it is wanted.
struct PictureKey: Hashable, Sendable {
    let name: PictureHelper.Name
    let size: PictureSize
}

/// Small pictures in memory, so many and so many bytes at most. Those used last stay.
struct KeptPictures {
    private let most: Int
    private let mostBytes: Int
    private var pictures: [PictureKey: CGImage] = [:]
    /// The keys of ``pictures``, the one used last at the end.
    private var order: [PictureKey] = []
    private var bytes = 0

    init(most: Int, mostBytes: Int = .max) { (self.most, self.mostBytes) = (most, mostBytes) }

    var count: Int { pictures.count }
    /// The items that they belong to.
    var ids: Set<Int64> { Set(order.map(\.name.id)) }

    mutating func picture(_ key: PictureKey) -> CGImage? {
        guard let picture = pictures[key] else { return nil }
        order.removeAll { $0 == key }
        order.append(key)
        return picture
    }

    mutating func keep(_ picture: CGImage, as key: PictureKey) {
        remove(key)
        pictures[key] = picture
        order.append(key)
        bytes += Self.size(picture)
        while let oldest = order.first, order.count > most || bytes > mostBytes { remove(oldest) }
    }

    mutating func drop(where isDropped: (PictureKey) -> Bool) { for key in order.filter(isDropped) { remove(key) } }

    private mutating func remove(_ key: PictureKey) {
        guard let picture = pictures.removeValue(forKey: key) else { return }
        order.removeAll { $0 == key }
        bytes -= Self.size(picture)
    }

    private static func size(_ picture: CGImage) -> Int { picture.bytesPerRow * picture.height }
}
