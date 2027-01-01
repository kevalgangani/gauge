import Foundation

/// A PNG, piece by piece, for tests of files that were made to do harm.
struct MadeUpPNG {
    struct Chunk {
        var name: String
        var content: Data
        /// What the file says of its length, when that isn't the truth.
        var claimed: UInt32?
    }

    static let start = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    var chunks: [Chunk]

    /// The pieces of `data`, a sound PNG.
    init(_ data: Data) {
        chunks = []
        var rest = data.dropFirst(8)
        while rest.count >= 12 {
            let length = rest.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            let name = String(bytes: rest.dropFirst(4).prefix(4), encoding: .ascii) ?? ""
            chunks.append(Chunk(name: name, content: Data(rest.dropFirst(8).prefix(length))))
            rest = rest.dropFirst(12 + length)
        }
    }

    var names: [String] { chunks.map(\.name) }

    var data: Data {
        chunks.reduce(into: Self.start) { data, chunk in
            let named = Data(chunk.name.utf8) + chunk.content
            data.append(Self.bytes(chunk.claimed ?? UInt32(chunk.content.count)))
            data.append(named)
            data.append(Self.bytes(Self.checksum(named)))
        }
    }

    /// Puts `chunk` in `count` times, before the picture's own data.
    mutating func insert(_ chunk: Chunk, count: Int = 1) {
        let place = chunks.firstIndex { $0.name == "IDAT" } ?? 0
        chunks.insert(contentsOf: Array(repeating: chunk, count: count), at: place)
    }

    /// Texts and a color profile that are each `bytes` long once they are unpacked.
    static func packed(_ name: String, bytes: Int) -> Chunk {
        let start =
            switch name {
            // A keyword, that it is packed, and how; then a language and a translation.
            case "iTXt": Data("Comment\0\u{1}\0\0\0".utf8)
            // A name, and how it is packed.
            default: Data("Comment\0\0".utf8)
            }
        return Chunk(name: name, content: start + pack(Data(count: bytes)))
    }

    /// `data` as zlib packs it.
    static func pack(_ data: Data) -> Data {
        let packed = try? (data as NSData).compressed(using: .zlib) as Data
        var (low, high) = (UInt32(1), UInt32(0))
        for byte in data {
            low = (low + UInt32(byte)) % 65_521
            high = (high + low) % 65_521
        }
        return Data([0x78, 0x9C]) + (packed ?? Data()) + bytes(high << 16 | low)
    }

    private static func bytes(_ number: UInt32) -> Data { withUnsafeBytes(of: number.bigEndian) { Data($0) } }

    /// The CRC-32 that each piece ends with.
    private static func checksum(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { sum, byte in
            (0..<8).reduce(sum ^ UInt32(byte)) { sum, _ in sum >> 1 ^ (sum & 1 == 1 ? 0xEDB8_8320 : 0) }
        }
    }
}
