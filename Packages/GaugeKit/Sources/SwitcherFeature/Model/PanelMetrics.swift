import CoreGraphics

/// The sizes of what the panel shows, in points.
struct PanelMetrics: Equatable, Sendable {
    let size: PreviewSize

    /// The least room between the panel and the edges of the display, so it clearly lies on top.
    static let margin: CGFloat = 48
    /// Inside the panel's edge, between cards, and inside a card's edge. Each is half as wide
    /// again as the next or so, which keeps what belongs together together.
    static let padding: CGFloat = 16
    static let gap: CGFloat = 10
    static let inset: CGFloat = 8
    /// The row with the typed text, or with the shortcuts, at the system's text size.
    static let line: CGFloat = 24
    /// The narrowest panel: the shortcuts, or a few typed words and the count, fit on one line.
    static let narrowest: CGFloat = 340

    // MARK: - The grid

    /// The picture on a card. Windows are mostly wider than tall, about as displays are, 16 to 10.
    /// The normal width shows on a 13-inch display five cards side by side.
    var gridPicture: CGSize {
        let width: CGFloat =
            switch size {
            case .small: 168
            case .normal: 224
            case .large: 296
            case .extraLarge: 384
            }
        return CGSize(width: width, height: (width / 1.6).rounded())
    }

    /// Below the picture: the app's icon beside two lines of text.
    static let footer: CGFloat = 34

    /// A whole card, or one with only its picture.
    func gridCard(isMinimal: Bool) -> CGSize {
        let picture = gridPicture
        let footer = isMinimal ? 0 : Self.footer + Self.inset
        return CGSize(width: picture.width + 2 * Self.inset, height: picture.height + 2 * Self.inset + footer)
    }

    // MARK: - The row of icons

    /// An app's icon. It grows by less than the cards do: beyond this it would only be coarser.
    var icon: CGFloat {
        switch size {
        case .small: 48
        case .normal: 64
        case .large: 76
        case .extraLarge: 88
        }
    }

    /// The name under an icon.
    static let iconName: CGFloat = 16

    /// An icon with its name, wide enough for names of about twelve letters.
    var iconCard: CGSize {
        CGSize(width: icon + 32, height: icon + Self.iconName + 2 * Self.inset + 4)
    }

    /// The marked app's name over the title of its marked window.
    static let header: CGFloat = 42
    /// The height of the pictures above the icons, a little more than in the grid: only one app's
    /// windows are shown.
    var stripPicture: CGFloat { (gridPicture.height * 1.05).rounded() }
    /// The title under such a picture, or alone.
    static let title: CGFloat = 18

    /// The narrowest and widest card with a picture, as parts of its height. A terminal as tall
    /// as the display stays recognizable, and two displays wide doesn't push the others out.
    static let shapes: ClosedRange<CGFloat> = 0.75...2.2

    /// The card for a window with `frame`, as wide as the window's shape asks for.
    func stripCard(for frame: CGRect?) -> CGSize {
        let shape = frame.flatMap { $0.width > 0 && $0.height > 0 ? $0.width / $0.height : nil } ?? 1.6
        let width = stripPicture * min(max(shape, Self.shapes.lowerBound), Self.shapes.upperBound)
        return CGSize(width: width.rounded() + 2 * Self.inset, height: stripCardHeight(showsPictures: true))
    }

    /// The longest side a picture is shown with, in points.
    func longestPicture(in layout: SwitcherLayout) -> CGFloat {
        layout == .previews ? gridPicture.width : (stripPicture * Self.shapes.upperBound).rounded(.up)
    }

    /// The narrowest and widest card with only a title: a short word, and a line of text that can
    /// still be read at a glance.
    static let titleWidths: ClosedRange<CGFloat> = 88...280

    func stripCardHeight(showsPictures: Bool) -> CGFloat {
        showsPictures ? stripPicture + Self.title + 2 * Self.inset + 4 : Self.title + 2 * Self.inset
    }

    // MARK: - Scrolling

    /// Where to scroll to, moving as little as possible from `offset`, so that `range` can be seen
    /// in `visible` out of `content`, with a bit of what comes next if there is room for that too.
    static func offset(
        from offset: CGFloat, toShow range: ClosedRange<CGFloat>?, visible: CGFloat, content: CGFloat
    ) -> CGFloat {
        var offset = offset
        if let range {
            let spare = max(visible - (range.upperBound - range.lowerBound), 0)
            let margin = min(gap, spare / 2)
            offset = min(offset, range.lowerBound - margin)
            offset = max(offset, range.upperBound + margin - visible)
        }
        return min(max(offset, 0), max(content - visible, 0))
    }
}
