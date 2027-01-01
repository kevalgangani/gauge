import GaugeUI
import SwiftUI

/// Everything in the panel, each thing where the plan has it.
struct SwitcherPanelView: View {
    let model: PanelModel
    /// Called when VoiceOver presses an entry.
    let onChoose: (EntryID) -> Void

    /// Fast enough that the mark has arrived before the next press of a key held down, which
    /// come every 30 to 90 ms at the usual speeds, seems late.
    private static let glide = Animation.snappy(duration: 0.16, extraBounce: 0)

    var body: some View {
        let plan = model.plan
        ZStack(alignment: .topLeading) {
            ForEach(Array(plan.pieces.enumerated()), id: \.offset) { _, piece in
                PanelBackground(isSolid: model.isSolid).place(piece)
            }
            if let header = plan.header, let group = model.markedGroup {
                PanelHeader(group: group, title: model.session.markedEntry?.title ?? "").place(header)
            }
            cards
            icons
            if let message = plan.message {
                Text("No matches", bundle: .module)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .place(message)
            }
            if let line = plan.line {
                PanelLine(model: model).place(line)
            }
        }
        .frame(width: plan.size.width, height: plan.size.height, alignment: .topLeading)
        .animation(model.glides ? Self.glide : nil, value: model.session.mark)
    }

    // MARK: - Windows

    private var cards: some View {
        let area = model.plan.cardArea
        return ZStack(alignment: .topLeading) {
            if let marked = model.plan.cards.first(where: { $0.id == model.session.mark }) {
                Mark().place(marked.frame.offsetBy(dx: -area.minX, dy: -area.minY))
            }
            ForEach(model.plan.cards, id: \.id) { card in
                if let entry = model.session.entry(card.id) {
                    self.card(entry)
                        .opacity(model.session.closing.contains(card.id) ? Self.fading : 1)
                        .asButton(EntryState.spoken(entry), isMarked: card.id == model.session.mark) {
                            onChoose(card.id)
                        }
                        .place(card.frame.offsetBy(dx: -area.minX, dy: -area.minY))
                }
            }
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: Mark.radius, style: .continuous))
        .offset(x: area.minX, y: area.minY)
    }

    /// How much is left of an entry on its way out: clearly paler, and still readable.
    private static let fading = 0.4

    @ViewBuilder private func card(_ entry: SwitcherEntry) -> some View {
        switch model.look.layout {
        case .previews:
            GridCard(
                entry: entry, picture: picture(of: entry), size: model.look.metrics.gridPicture,
                isMinimal: model.look.isMinimal, hasCloseButton: entry.id == model.closeable)
        case .icons:
            StripCard(entry: entry, picture: picture(of: entry), height: model.look.metrics.stripPicture)
        case .simple:
            TitleCard(entry: entry)
        }
    }

    private func picture(of entry: SwitcherEntry) -> CGImage? {
        entry.window.flatMap { model.pictures.pictures[$0.id] }
    }

    // MARK: - Apps

    private var icons: some View {
        let area = model.plan.iconArea
        return ZStack(alignment: .topLeading) {
            if let marked = model.plan.icons.first(where: { $0.id == model.markedGroup?.id }) {
                Mark().place(marked.frame.offsetBy(dx: -area.minX, dy: -area.minY))
            }
            if let divider = model.plan.divider {
                Rectangle().fill(Color(nsColor: .separatorColor))
                    .place(CGRect(x: divider - area.minX, y: area.height * 0.1, width: 1, height: area.height * 0.8))
                    .accessibilityHidden(true)
            }
            ForEach(model.plan.icons, id: \.id) { icon in
                if let group = model.groups.first(where: { $0.id == icon.id }), let entry = model.entry(for: icon.id) {
                    let isClosing = group.entries.allSatisfy { model.session.closing.contains($0.id) }
                    AppIcon(group: group, side: model.look.metrics.icon)
                        .opacity(isClosing ? Self.fading : 1)
                        .asButton(
                            EntryState.spoken(group, standingFor: entry), isMarked: entry.id == model.session.mark
                        ) { onChoose(entry.id) }
                        .place(icon.frame.offsetBy(dx: -area.minX, dy: -area.minY))
                }
            }
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
        .clipped()
        .offset(x: area.minX, y: area.minY)
    }
}

/// The highlight behind the entry that will be chosen.
struct Mark: View {
    static let radius: CGFloat = 10

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        shape.fill(Color.accentColor.opacity(0.28))
            .overlay { shape.strokeBorder(Color.accentColor, lineWidth: 2) }
            .accessibilityHidden(true)
    }
}

/// The marked app's name and number of windows, over the title of its marked window.
struct PanelHeader: View {
    let group: AppGroup
    let title: String

    var body: some View {
        VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: PanelMetrics.gap) {
                Text(verbatim: group.app.name).font(Font(PanelText.name))
                Text(EntryState.count(of: group)).font(Font(PanelText.detail)).foregroundStyle(.secondary)
            }
            if group.hasWindow {
                Text(verbatim: title).font(Font(PanelText.title)).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Each entry says all of this itself.
        .accessibilityHidden(true)
    }
}

/// The typed text with the number of matches, or else the shortcuts that apply.
struct PanelLine: View {
    let model: PanelModel

    var body: some View {
        if model.session.isFiltering {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                // The end of a long text is what is being typed.
                Text(verbatim: model.session.filter).lineLimit(1).truncationMode(.head)
                Spacer(minLength: PanelMetrics.gap)
                Text(EntryState.filterCount(model.session)).foregroundStyle(.secondary).monospacedDigit()
                    .layoutPriority(1)
            }
            .font(.body)
            .accessibilityElement(children: .combine)
        } else {
            HStack(spacing: 14) {
                ForEach(Array(model.hints.enumerated()), id: \.offset) { _, hint in
                    HStack(spacing: 4) {
                        Text(verbatim: hint.keys)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        Text(hint.action)
                    }
                }
            }
            .font(Font(PanelText.detail))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .accessibilityElement(children: .combine)
        }
    }
}

extension View {
    /// Puts the view at `frame`, measured from the top left of the stack it is in.
    func place(_ frame: CGRect) -> some View {
        self.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }

    /// One button for VoiceOver that says `label`, in place of whatever the view is made of.
    fileprivate func asButton(_ label: String, isMarked: Bool, press: @escaping () -> Void) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityAddTraits(isMarked ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, press)
    }
}
