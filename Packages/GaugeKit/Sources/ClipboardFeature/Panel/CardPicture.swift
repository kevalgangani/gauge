import SwiftUI

/// A picture that is loaded while it is in sight, with something else in its place until then.
struct CardPicture<Placeholder: View>: View {
    enum Source: Hashable {
        /// What was copied as this item, its longer side so many points long.
        case clip(Int64, side: CGFloat)
        /// A file of a link's preview, large enough to fill this.
        case preview(String, clip: Int64, CGSize)
    }

    let source: Source
    /// Whether it fills its place whatever its shape is. Otherwise it keeps its shape and is never enlarged.
    var fills = true
    /// When its item was last used. The newest are loaded first.
    let date: Date
    /// Gets whether it is still loading.
    @ViewBuilder let placeholder: (Bool) -> Placeholder

    @Environment(\.cardPictures) private var pictures
    @Environment(\.displayScale) private var scale
    @State private var picture: CGImage?
    @State private var isLoading = true

    var body: some View {
        // Not a group: that is nothing at all while the placeholder is empty, and then the task never begins.
        ZStack {
            if let picture {
                if fills {
                    Image(decorative: picture, scale: scale).resizable()
                } else {
                    Image(decorative: picture, scale: scale).resizable().scaledToFit()
                        .frame(maxWidth: CGFloat(picture.width) / scale, maxHeight: CGFloat(picture.height) / scale)
                }
            } else {
                placeholder(isLoading)
            }
        }
        // It ends when the card leaves the sight.
        .task(id: source) {
            let found = await load()
            guard !Task.isCancelled else { return }
            (picture, isLoading) = (found, false)
        }
    }

    private func load() async -> CGImage? {
        guard let pictures else { return nil }
        switch source {
        case .clip(let id, let side): return await pictures.thumbnails.picture(id, side: side, scale: scale, date: date)
        case .preview(let name, let id, let size):
            return await pictures.thumbnails.picture(
                at: pictures.file(name), of: id, covering: size, scale: scale, date: date)
        }
    }
}

/// How a picture is put into its place on a card.
struct ImageFit: Equatable {
    /// How much longer or narrower than its place a picture may be to fill it and lose its edges.
    private static let mostCut = 2.0

    /// How large it is drawn, in points. One that fills its place is larger than that.
    let size: CGSize
    /// Whether its edges are cut off.
    let isCut: Bool

    /// The longer side.
    var side: CGFloat { max(size.width, size.height) }

    /// `pixels`: its size, if it is known. `scale`: how many pixels a point has.
    init(_ pixels: CGSize?, in area: CGSize, scale: CGFloat) {
        guard let pixels, pixels.width > 0, pixels.height > 0 else {
            (size, isCut) = (area, false)
            return
        }
        let factors = [area.width / pixels.width, area.height / pixels.height]
        let (least, most) = (min(factors[0], factors[1]), max(factors[0], factors[1]))
        isCut = most <= 1 / scale && most <= least * Self.mostCut
        // A small one keeps its size.
        let factor = isCut ? most : min(least, 1 / scale)
        size = CGSize(width: pixels.width * factor, height: pixels.height * factor)
    }
}
