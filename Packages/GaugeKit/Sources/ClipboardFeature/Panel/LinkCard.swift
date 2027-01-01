import SwiftUI

/// A link: the picture, title and site of its page, or its address when there is no preview.
struct LinkCard: View {
    private static let picture = CGSize(width: CardView.size.width, height: 112)

    let clip: Clip

    private var preview: LinkPreview? { clip.preview }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            top.frame(maxWidth: .infinity).frame(height: Self.picture.height).clipped()
            VStack(alignment: .leading, spacing: 3) {
                // What the site says, as plain text.
                Text(verbatim: CardText.linkTitle(of: clip) ?? CardText.site(of: clip))
                    .font(.system(size: 14, weight: .semibold))
                below
            }
            .lineLimit(2)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }

    @ViewBuilder private var below: some View {
        if preview?.state == .waiting {
            LoadingBar().frame(width: 162, height: 12).padding(.top, 5)
        } else {
            let isTitled = CardText.linkTitle(of: clip) != nil
            Text(verbatim: isTitled ? CardText.site(of: clip) : CardText.address(of: clip))
                .font(.callout)
                .foregroundStyle(.quiet)
        }
    }

    @ViewBuilder private var top: some View {
        switch preview?.state {
        case .waiting: LoadingBar(radius: 0)
        case .ready:
            if let image = preview?.imageFile {
                CardPicture(source: .preview(image, clip: clip.id, Self.picture), date: clip.date) { isLoading in
                    if isLoading { LinkGround() } else { LinkPlate { chain } }
                }
                .scaledToFill()
            } else {
                LinkPlate { chain }
            }
        case .noImage: LinkPlate { siteIcon }
        case .unreachable, .skipped, nil: LinkPlate { chain }
        }
    }

    private var chain: some View {
        Image(systemName: "link").font(.system(size: 20, weight: .medium)).accessibilityHidden(true)
    }

    /// The site's own icon, or its first letter.
    @ViewBuilder private var siteIcon: some View {
        let letter = Text(verbatim: CardText.site(of: clip).prefix(1).uppercased())
            .font(.system(size: 22, weight: .bold))
        if let icon = preview?.iconFile {
            CardPicture(source: .preview(icon, clip: clip.id, LinkPlate<Text>.size), date: clip.date) { isLoading in
                if !isLoading { letter }
            }
            .scaledToFill()
        } else {
            letter
        }
    }
}

/// What is behind a link's sign.
private struct LinkGround: View {
    var body: some View { Color(nsColor: .secondarySystemFill) }
}

/// A sign on a small tile, in place of a link's picture.
private struct LinkPlate<Sign: View>: View {
    static var size: CGSize { CGSize(width: 46, height: 46) }

    @ViewBuilder let sign: Sign

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        ZStack {
            LinkGround()
            sign
                .foregroundStyle(.quiet)
                .frame(width: Self.size.width, height: Self.size.height)
                .background(CardBackground())
                .clipShape(shape)
                .overlay { shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1) }
        }
    }
}

/// A bar where something is still to come. It fades in and out while the panel is open, unless the user wants less
/// motion.
private struct LoadingBar: View {
    var radius: CGFloat = 4
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.isPanelOpen) private var isOpen

    var body: some View {
        let bar = RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(nsColor: .secondarySystemFill))
        if isOpen, !isStill {
            bar.phaseAnimator([1, 0.45]) { bar, opacity in
                bar.opacity(opacity)
            } animation: { _ in
                .easeInOut(duration: 1.3)
            }
        } else {
            bar
        }
    }
}
