import SwiftUI

/// What a card shows beside its item.
struct CardState: Equatable {
    /// Whether its card is among those that are selected.
    enum Mark: Equatable {
        case none
        /// Selected, and the one the keys move from.
        case focused
        /// Selected along with the focused one.
        case selected
    }

    /// Whether nothing of its content may be shown.
    var isHidden = false
    /// Whether its files are gone.
    var isMissing = false
    var mark = Mark.none
    /// Whether several are selected. Then each has a tick for those who can't go by colors.
    var isOneOfSeveral = false
    /// The name of the collection it is in.
    var collection: String?
}

/// What the cards take their pictures from.
@MainActor
struct CardPictures {
    let thumbnails: Thumbnails
    let icons: AppIcons
    /// Where a picture or icon of a ``LinkPreview`` is.
    let file: (String) -> URL

    init(
        store: ClipStore, icons: AppIcons, helper: PictureHelper = PictureHelper(), queue: PictureQueue = PictureQueue()
    ) {
        thumbnails = Thumbnails(store: store, helper: helper, queue: queue)
        self.icons = icons
        file = { store.previewFile($0) }
    }
}

extension EnvironmentValues {
    /// Nil where there are no pictures.
    @Entry var cardPictures: CardPictures?
    /// Whether the panel is open. Nothing moves in one that isn't.
    @Entry var isPanelOpen = false
    /// Whether the panel has the keyboard.
    @Entry var isPanelInUse = true
}

/// One item of the history: what was copied, over the app it is from and when.
struct CardView: View {
    static let size = CGSize(width: 226, height: 236)
    static let radius: CGFloat = 12
    /// The part above the footer.
    static let content = CGSize(width: size.width, height: size.height - CardFooter.height - 1)

    let clip: Clip
    let state: CardState
    /// The words in the search field.
    let matching: String
    let now: Date

    @Environment(\.cardPictures) private var pictures
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var hasTicks
    @Environment(\.isPanelInUse) private var isInUse

    init(clip: Clip, state: CardState, matching: String, now: Date) {
        // Nothing below can show what isn't there.
        self.clip = state.isHidden ? clip.withoutContent : clip
        self.state = state
        self.matching = matching
        self.now = now
    }

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
            Divider()
            CardFooter(clip: clip, now: now)
        }
        .frame(width: Self.size.width)
        // Lower only on a very low screen.
        .frame(minHeight: 100, idealHeight: Self.size.height, maxHeight: Self.size.height)
        .background(CardBackground())
        .clipShape(shape)
        .background { CardShadow() }
        .overlay { shape.strokeBorder(edge, lineWidth: 1) }
        .overlay(alignment: .topTrailing) { if hasTicks, state.isOneOfSeveral, state.mark != .none { tick } }
        .overlay { CardMark(mark: state.mark) }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(
            state.mark == .focused && state.isOneOfSeveral ? Text("current item", bundle: .module) : Text(verbatim: "")
        )
        .accessibilityLabel(
            Text(
                verbatim: CardText.spoken(
                    clip, state, app: pictures?.icons.name(of: clip.source) ?? clip.source.name, matching: matching,
                    now: now)))
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.radius, style: .continuous) }

    private var edge: Color { contrast == .increased ? .primary.opacity(0.6) : Color(nsColor: .separatorColor) }

    private var tick: some View {
        Image(systemName: "checkmark.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, isInUse ? Color.accentColor : Color(nsColor: .secondaryLabelColor))
            .font(.system(size: 20))
            .background(.white, in: Circle().inset(by: 1))
            .padding(8)
    }

    @ViewBuilder private var content: some View {
        if state.isHidden {
            HiddenCard(kind: clip.kind)
        } else {
            switch clip.kind {
            case .text: TextCard(text: clip.excerpt)
            case .link: LinkCard(clip: clip)
            case .image: ImageCard(clip: clip, matching: matching)
            case .files: FilesCard(clip: clip, isMissing: state.isMissing)
            case .color: ColorCard(code: clip.excerpt)
            }
        }
    }
}

extension ShapeStyle where Self == Color {
    /// For what matters less. The system's secondary color is too pale for small letters in light: this has more than
    /// 4.5:1, and like that one it gets stronger with Increase Contrast.
    /// Within it, `.primary` is this color too, and `Color.primary` the strong one.
    static var quiet: Color { Color(nsColor: .labelColor).opacity(0.7) }
}

/// A soft shadow under a card, of plain shapes: a blurred one would be drawn anew while the strip moves.
private struct CardShadow: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: CardView.radius + 1, style: .continuous).fill(.black.opacity(0.03))
                .padding(-1).offset(y: 1.5)
            RoundedRectangle(cornerRadius: CardView.radius, style: .continuous).fill(.black.opacity(0.06))
                .offset(y: 1)
        }
    }
}

/// The ground of a card: paper in light, and a little lighter than the panel in dark.
struct CardBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Color(nsColor: .textBackgroundColor)
            if scheme == .dark { Color(nsColor: .quaternarySystemFill) }
        }
    }
}

/// The ring around a selected card: a strong one around the focused one, and a thin one around the others.
private struct CardMark: View {
    let mark: CardState.Mark
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isPanelInUse) private var isInUse

    /// Gray while the panel doesn't have the keyboard. The gray that macOS has for the ground of a selected row can't
    /// be seen in a ring as thin as this.
    private var color: Color { isInUse ? .accentColor : Color(nsColor: .secondaryLabelColor) }

    private var width: CGFloat {
        switch mark {
        case .none: 0
        case .focused: contrast == .increased ? 4 : 3
        case .selected: 1.5
        }
    }

    var body: some View {
        if mark != .none {
            RoundedRectangle(cornerRadius: CardView.radius + width, style: .continuous)
                .strokeBorder(color, lineWidth: width)
                .padding(-width)
        }
    }
}

/// A hidden item: dots, always as many, and what kind it is.
struct HiddenCard: View {
    let kind: ClipKind

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: "lock.fill").font(.system(size: 20)).accessibilityHidden(true)
            Text(verbatim: CardText.dots(12)).font(.body.weight(.semibold)).tracking(1).foregroundStyle(Color.primary)
                .accessibilityHidden(true)
            VStack(spacing: 2) {
                Text(verbatim: CardText.hiddenName(of: kind)).fontWeight(.semibold).foregroundStyle(Color.primary)
                Text("Looks like a password or key", bundle: .module)
            }
        }
        .foregroundStyle(.quiet)
        .multilineTextAlignment(.center)
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
