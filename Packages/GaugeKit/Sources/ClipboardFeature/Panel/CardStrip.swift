import SwiftUI

/// The cards in a row, the newest first. Only those in sight are built.
struct CardStrip: View {
    /// Between two cards, half of it on either side of each. So the ring of one at the edge has room.
    private static let gap: CGFloat = 12
    /// Before the first and after the last.
    private static let edge = 16 - gap / 2
    /// From the last of these on, the next items are read.
    private static let nearEnd = 20

    let model: PanelModel
    let now: Date

    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.layoutDirection) private var direction
    @Environment(\.cardPictures) private var pictures
    /// Whether the list is to be another one, and the strip goes to what is selected in it.
    @State private var isOther = false
    @State private var scroller = StripScroller()

    /// Names the place before the first card.
    private struct Start: Hashable {}

    /// What is listed, and in which opening.
    private struct Listed: Equatable {
        let filter: ClipFilter
        let kind: ClipKind?
        let search: String
        let isOpen: Bool
        let opening: Int
    }

    private var listed: Listed {
        Listed(
            filter: model.filter, kind: model.kind, search: model.search, isOpen: model.isOpen, opening: model.opening)
    }

    /// The card the keys move from, and when its item was last used: that moves it to the front, and the strip follows.
    private struct Focus: Equatable {
        let id: Int64
        let date: Date
    }

    private var focus: Focus? {
        guard let id = model.selection.last, let clip = model.clips.first(where: { $0.id == id }) else { return nil }
        return Focus(id: id, date: clip.date)
    }

    var body: some View {
        ScrollViewReader { strip in
            ScrollView(.horizontal) { cards }
                .scrollIndicators(.never)
                .onChange(of: listed) { old, new in
                    isOther = true
                    if old.isOpen != new.isOpen || old.opening != new.opening { showSelected(in: strip) }
                }
                .onChange(of: focus) { old, focus in
                    guard let focus else { return }
                    if isOther || isStill || !model.isOpen {
                        show(focus.id, in: strip)
                    } else {
                        withAnimation(.snappy(duration: 0.2)) { show(focus.id, in: strip) }
                    }
                    if old?.id != focus.id { speak(focus.id) }
                }
                .onChange(of: model.clips.map(\.id)) { old, new in
                    if isOther { return showSelected(in: strip) }
                    scroller.keepInPlace(
                        old, new, width: CardView.size.width + Self.gap, edge: Self.edge,
                        isMirrored: direction == .rightToLeft)
                }
                // Also when the other list has the same items, and nothing else changes.
                .task(id: listed) {
                    isOther = true
                    guard model.isOpen else { return }
                    // Asking the model to settle would search at each key press.
                    repeat {
                        try? await Task.sleep(for: .milliseconds(20))
                    } while model.awaitsSelection && !Task.isCancelled
                    guard !Task.isCancelled else { return }
                    showSelected(in: strip)
                    isOther = false
                }
        }
        .accessibilityLabel(Text("Copied items", bundle: .module))
    }

    private func showSelected(in strip: ScrollViewProxy) {
        if let id = model.selection.last { show(id, in: strip) }
    }

    /// The first card with the margin before it.
    private func show(_ id: Int64, in strip: ScrollViewProxy) {
        if id == model.clips.first?.id { strip.scrollTo(Start()) } else { strip.scrollTo(id) }
    }

    private var cards: some View {
        scroller.note(isMirrored: direction == .rightToLeft)
        let clips = model.clips
        let last = Set(clips.suffix(Self.nearEnd).map(\.id))
        let selection = model.selection
        let search = model.search
        return LazyHStack(spacing: 0) {
            ForEach(clips) { clip in
                StripCell(
                    model: model, clip: clip, mark: mark(of: clip.id, in: selection),
                    isOneOfSeveral: selection.count > 1,
                    // Only these show what was found, and the others needn't be drawn again for each letter.
                    matching: clip.kind == .image ? search : "", now: now
                )
                .padding(.horizontal, Self.gap / 2)
                .onAppear {
                    if last.contains(clip.id) { Task { await model.loadMore() } }
                }
            }
        }
        .padding(.horizontal, Self.edge)
        .padding(.vertical, 6)
        .background(scroller.finder)
        // Not in the row: there all have one width, and SwiftUI goes by that.
        .background(alignment: .leading) { Color.clear.frame(width: Self.edge).id(Start()) }
    }

    private func mark(of id: Int64, in selection: [Int64]) -> CardState.Mark {
        if selection.last == id { return .focused }
        return selection.count > 1 && selection.contains(id) ? .selected : .none
    }

    /// VoiceOver is in the search field while the arrow keys move from card to card.
    private func speak(_ id: Int64) {
        guard model.isOpen, NSWorkspace.shared.isVoiceOverEnabled,
            let clip = model.clips.first(where: { $0.id == id })
        else { return }
        let state = CardState(
            isHidden: model.isHidden(clip), isMissing: model.missing.contains(id),
            collection: model.collectionName(of: clip))
        let text = CardText.spoken(
            clip, state, app: pictures?.icons.name(of: clip.source) ?? clip.source.name, matching: model.search,
            now: now)
        AccessibilityNotification.Announcement(text).post()
    }
}

/// A card that can be clicked, and has a menu.
private struct StripCell: View {
    let model: PanelModel
    let clip: Clip
    let mark: CardState.Mark
    let isOneOfSeveral: Bool
    let matching: String
    let now: Date

    var body: some View {
        let state = CardState(
            isHidden: model.isHidden(clip), isMissing: model.missing.contains(clip.id), mark: mark,
            isOneOfSeveral: isOneOfSeveral, collection: model.collectionName(of: clip))
        let menu = ClipMenu(model: model, ids: [clip.id])
        CardView(clip: clip, state: state, matching: matching, now: now)
            // Together, so the first click of two selects without waiting for the second.
            .gesture(TapGesture(count: 2).onEnded { Task { await model.perform(.paste, on: [clip.id]) } })
            .simultaneousGesture(TapGesture().onEnded { model.click(clip.id, NSEvent.modifierFlags) })
            .overlay { CardMenuArea(model: model, id: clip.id) }
            .accessibilityAddTraits(mark == .none ? .isButton : [.isButton, .isSelected])
            .accessibilityAction { menu.run(menu.offered.first ?? .pin) }
            .accessibilityActions {
                ForEach(menu.offered, id: \.self) { action in
                    Button {
                        menu.run(action)
                    } label: {
                        Text(verbatim: menu.name(of: action))
                    }
                }
            }
    }
}
