import GaugeUI
import SwiftUI

/// A window in the grid: its picture over the app's icon, the title and the app's name.
struct GridCard: View {
    let entry: SwitcherEntry
    let picture: CGImage?
    let size: CGSize
    let isMinimal: Bool
    let hasCloseButton: Bool

    var body: some View {
        VStack(spacing: PanelMetrics.inset) {
            WindowPicture(entry: entry, picture: picture).frame(width: size.width, height: size.height)
            if !isMinimal { footer }
        }
        .padding(PanelMetrics.inset)
        .overlay(alignment: .topLeading) {
            if hasCloseButton { CloseButton() }
        }
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Image(nsImage: ProcessIconCache.shared.icon(for: entry.app.pid)).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: entry.title).font(Font(PanelText.title))
                if entry.window != nil, !entry.titleNamesApp {
                    Text(verbatim: entry.app.name).font(Font(PanelText.detail)).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            StateMarks(entry: entry)
        }
        .frame(width: size.width, height: PanelMetrics.footer)
    }

    /// The width the title has beside the icon and the marks.
    static func titleWidth(_ entry: SwitcherEntry, cardWidth: CGFloat) -> CGFloat {
        let marks = CGFloat(EntryState.marks(of: entry).count) * PanelText.mark
        return cardWidth - 2 * PanelMetrics.inset - 28 - 2 * 7 - marks
    }
}

/// A window above the row of icons: its picture over the title.
struct StripCard: View {
    let entry: SwitcherEntry
    let picture: CGImage?
    let height: CGFloat

    var body: some View {
        VStack(spacing: 4) {
            WindowPicture(entry: entry, picture: picture).frame(height: height)
            CardTitle(entry: entry).frame(height: PanelMetrics.title)
        }
        .padding(PanelMetrics.inset)
    }
}

/// A window above the row of icons without a picture.
struct TitleCard: View {
    let entry: SwitcherEntry

    var body: some View {
        CardTitle(entry: entry).padding(PanelMetrics.inset)
    }
}

/// A window's title with its marks.
private struct CardTitle: View {
    let entry: SwitcherEntry

    var body: some View {
        HStack(spacing: 4) {
            Text(verbatim: entry.title).font(Font(PanelText.title)).lineLimit(1)
            StateMarks(entry: entry)
        }
        .frame(maxWidth: .infinity)
    }
}

/// An app in the row of icons, with its number of windows or else the state of its only one.
struct AppIcon: View {
    let group: AppGroup
    let side: CGFloat

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: ProcessIconCache.shared.icon(for: group.app.pid)).resizable()
                .frame(width: side, height: side)
                .overlay(alignment: .topTrailing) { badge.offset(x: 8, y: -2) }
            Text(verbatim: group.app.name).font(Font(PanelText.detail)).lineLimit(1)
                .frame(height: PanelMetrics.iconName)
        }
        .padding(PanelMetrics.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var badge: some View {
        if group.windows.count > 1 {
            Text(group.windows.count, format: .number).monospacedDigit().badge()
        } else if let entry = group.windows.first, let state = EntryState.marks(of: entry).first {
            Image(systemName: state.symbol).badge()
        }
    }
}

extension View {
    /// A small capsule that stays readable on any icon.
    fileprivate func badge() -> some View {
        font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color(nsColor: .labelColor))
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
            .overlay { Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1) }
    }
}

/// A window's picture in its own shape, or its app's icon while there is none.
private struct WindowPicture: View {
    let entry: SwitcherEntry
    let picture: CGImage?

    var body: some View {
        if let picture {
            Image(decorative: picture, scale: 1)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                // A window's own edge can be the same colour as the panel.
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                // A small window isn't blown up beyond its real size.
                .frame(maxWidth: entry.window?.frame?.width, maxHeight: entry.window?.frame?.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: PanelMetrics.inset) {
                Image(nsImage: ProcessIconCache.shared.icon(for: entry.app.pid)).resizable()
                    .scaledToFit()
                    // Small enough to leave room for the words, and never coarser than icons are.
                    .frame(maxWidth: 72, maxHeight: 72)
                if entry.hasNoWindow {
                    Text("No open windows", bundle: .module).font(Font(PanelText.detail)).foregroundStyle(.secondary)
                }
            }
            .padding(PanelMetrics.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}

/// A mark for each state an entry is in.
private struct StateMarks: View {
    let entry: SwitcherEntry

    var body: some View {
        let states = EntryState.marks(of: entry)
        if !states.isEmpty {
            HStack(spacing: 4) {
                ForEach(states, id: \.self) { Image(systemName: $0.symbol).imageScale(.small) }
            }
            .font(Font(PanelText.detail))
            .foregroundStyle(.secondary)
        }
    }
}

/// The button that closes the window of the card under the pointer. ``PanelPlan`` knows where a
/// click on it counts.
private struct CloseButton: View {
    var body: some View {
        let area = PanelPlan.closeButton(of: .zero)
        Image(systemName: "xmark.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, Color(nsColor: .darkGray))
            .font(.system(size: 18))
            .frame(width: area.width, height: area.height)
            .offset(x: area.minX, y: area.minY)
    }
}
