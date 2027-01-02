import CoreGraphics
import Foundation
import ImageIO

/// A picture that was copied, as far as Gauge's own process may look at it.
///
/// Whatever ImageIO is asked about a file, if only for the size, it first reads all the notes and texts that are in it:
/// 41 KB can take gigabytes, or never end. So in Gauge it gets only what ``PictureFile`` has put together. Of any other
/// data it is asked just for the type, which reads none of that.
enum CopiedPicture {
    /// None that macOS knows.
    case nothing
    /// A PNG or a JPEG with nothing in it but the picture.
    case safe(CGImageSource, type: String)
    /// Any other. It is for ``PictureHelper``.
    case foreign

    /// What `data` is decides, and not what it was called when it was copied.
    init(_ data: Data) {
        guard data.starts(with: PictureFile.pngStart) || data.starts(with: JPEGFile.start) else {
            self = PictureDecoder.source(data) == nil ? .nothing : .foreign
            return
        }
        let cleaned = PictureFile.cleaned(data).flatMap(PictureDecoder.source)
        self = cleaned.map { .safe($0.source, type: $0.type) } ?? .foreign
    }

    /// The size that `data` is shown in, as far as Gauge can tell: nil for what is no picture, and when it takes
    /// ``PictureHelper`` to find out, which `isForeign` says.
    static func size(of data: Data) -> (size: CGSize?, isForeign: Bool) {
        if data.starts(with: PictureFile.pngStart) {
            // It says it at its start, also when the rest of it can't be read.
            let size = PictureFile.size(ofPNG: data)
            return (size, size == nil)
        }
        if let jpeg = JPEGFile(data, onlySize: true) { return (jpeg.size, jpeg.size == nil) }
        return (nil, PictureDecoder.source(data) != nil)
    }
}
