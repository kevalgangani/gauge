import SwiftUI

/// The app an item is from or the item's own name, whether it is pinned, and when it was copied.
struct CardFooter: View {
    static let height: CGFloat = 33

    let clip: Clip
    let now: Date
    @Environment(\.cardPictures) private var pictures

    var body: some View {
        HStack(spacing: 7) {
            icon.frame(width: AppIcons.side, height: AppIcons.side)
            who.lineLimit(1).truncationMode(.tail)
            if clip.isPinned {
                Image(systemName: "pin.fill").foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
            Text(verbatim: CardText.time(clip.date, now: now)).lineLimit(1).fixedSize()
        }
        .font(.subheadline)
        .foregroundStyle(.quiet)
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .task(id: clip.source.bundleID) {
            if let id = clip.source.bundleID { await pictures?.icons.load(id) }
        }
    }

    @ViewBuilder private var who: some View {
        if let name = clip.name {
            Text(verbatim: name).fontWeight(.semibold).foregroundStyle(Color.primary)
        } else if let app = pictures?.icons.name(of: clip.source) ?? clip.source.name {
            Text(verbatim: app)
        }
    }

    @ViewBuilder private var icon: some View {
        if let icon = pictures?.icons.icon(of: clip.source) {
            Image(decorative: icon, scale: 1).resizable()
        } else {
            Image(systemName: clip.source.isOtherDevice ? "macbook.and.iphone" : "app.dashed").imageScale(.medium)
        }
    }
}
