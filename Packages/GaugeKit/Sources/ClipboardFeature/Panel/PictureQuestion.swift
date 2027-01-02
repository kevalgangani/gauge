import CoreGraphics
import Foundation

/// What ``PictureHelper``'s process is asked about a picture, as the arguments it is started with.
enum PictureQuestion: Equatable {
    /// To make it small.
    case picture(PictureSize)
    /// The size it is shown in.
    case size
    /// To make it as small as the preview of a link, which has this width.
    case preview(width: Int)

    private static let sizes = 1...10_000

    var arguments: [String] {
        switch self {
        case .picture(let size):
            [size.room.width, size.room.height].map { String(Int($0)) } + [size.fills ? "fill" : "fit"]
        case .size: ["size"]
        case .preview(let width): ["preview", String(width)]
        }
    }

    /// The most bytes that an answer can have.
    var mostBytes: Int {
        switch self {
        case .picture(let size): PictureDecoder.mostBytes(size)
        case .size: 100
        case .preview(let width): PreviewPictures.mostBytes(ofWidth: width)
        }
    }

    /// Nil unless they are exactly those of a question.
    init?(_ arguments: [String]) {
        let numbers = arguments.compactMap { Int($0) }.filter(Self.sizes.contains)
        switch (arguments.count, numbers.count) {
        case (3, 2):
            let room = CGSize(width: numbers[0], height: numbers[1])
            self = .picture(PictureSize(room: room, fills: arguments[2] == "fill"))
        case (1, 0): self = .size
        case (2, 1): self = .preview(width: numbers[0])
        default: return nil
        }
        guard self.arguments == arguments else { return nil }
    }

    /// The answer about the picture in `data`, whatever that takes; nil when it can't be opened. Only for the process.
    func answer(to data: Data) -> Data? {
        if case .preview(let width) = self { return PreviewPictures.small(data, width: width) }
        guard let (source, _) = PictureDecoder.source(data) else { return nil }
        guard case .picture(let size) = self else { return PictureDecoder.answer(sizeOf: source) }
        return PictureDecoder.decode(source, size).flatMap(PictureDecoder.answer)
    }
}
