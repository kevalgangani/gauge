import SwiftUI

/// A picture that was copied, and the words of a search that were found in it.
struct ImageCard: View {
    let clip: Clip
    let matching: String
    @Environment(\.displayScale) private var scale

    var body: some View {
        let fit = ImageFit(clip.pixelSize, in: CardView.content, scale: scale)
        ZStack {
            Color(nsColor: .secondarySystemFill)
            // Without a size, the picture itself tells its shape.
            let isKnown = clip.pixelSize != nil
            CardPicture(source: .clip(clip.id, side: fit.side), fills: isKnown, date: clip.date) { isLoading in
                if !isLoading {
                    Image(systemName: "photo").font(.system(size: 28)).foregroundStyle(.quiet)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: fit.size.width, maxHeight: fit.size.height)
            .aspectRatio(fit.size, contentMode: fit.isCut ? .fill : .fit)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) { found }
    }

    @ViewBuilder private var found: some View {
        if let text = clip.imageText, let found = FoundText(in: text, matching: matching) {
            Text("Text in image: \(Text(marked(found)))", bundle: .module)
                .font(.subheadline)
                .foregroundStyle(.white)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .padding(8)
        }
    }

    private func marked(_ found: FoundText) -> AttributedString {
        found.parts.reduce(into: AttributedString()) { all, part in
            var text = AttributedString(part.text)
            if part.isFound {
                text.backgroundColor = .yellow
                text.foregroundColor = .black
            }
            all += text
        }
    }
}
