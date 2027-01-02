import GaugeUI
import SwiftUI

/// Everything in the panel: the top row, the cards or why there are none, and the keys.
struct PanelView: View {
    let model: PanelModel
    private let quickLook: QuickLook?
    @Binding private var isQueueOpen: Bool
    private let queued: () -> Int
    private let openSettings: () -> Void
    private let onShow: () -> Void
    private let patience: Duration

    @Environment(\.accessibilityReduceTransparency) private var isSolid
    /// Whether the list takes so long that the panel shows without it.
    @State private var isLate = false
    @State private var pictures: CardPictures
    /// What the times on the cards are counted from.
    @State private var now: Date

    /// `isQueueOpen`: whether the queue's box is open, which the button beside the types says and changes.
    /// `queued`: how many items are in it, which the button says too.
    /// `quickLook` lies over the cards while it is open.
    /// `openSettings` opens Clipboard's page in Settings.
    /// `onShow` runs when something is drawn for the first time. The list isn't waited for longer than `patience`.
    init(
        model: PanelModel, quickLook: QuickLook? = nil, isQueueOpen: Binding<Bool> = .constant(false),
        queued: @escaping () -> Int = { 0 },
        openSettings: @escaping () -> Void = {}, onShow: @escaping () -> Void = {},
        patience: Duration = .milliseconds(200), pictures: CardPictures? = nil
    ) {
        self.model = model
        self.quickLook = quickLook
        _isQueueOpen = isQueueOpen
        self.queued = queued
        self.openSettings = openSettings
        self.onShow = onShow
        self.patience = patience
        _pictures = State(initialValue: pictures ?? CardPictures(store: model.store, icons: AppIcons()))
        _now = State(initialValue: model.store.now())
    }

    /// Until then it is only clear: the search field is there from the start, and has the keyboard.
    private var isShown: Bool { model.hasLoaded || isLate }

    /// Whether something lies over the cards. Then nothing behind it can be used.
    private var isCovered: Bool { model.form != nil || quickLook?.isOpen == true }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PanelBackground.radius, style: .continuous)
        VStack(spacing: 0) {
            TopRow(model: model, isQueueOpen: $isQueueOpen, queued: queued(), openSettings: openSettings)
            Group {
                if !model.clips.isEmpty {
                    CardStrip(model: model, now: now)
                } else if model.hasLoaded {
                    EmptyPanel(model: model)
                } else {
                    Color.clear
                }
            }
            .frame(maxHeight: .infinity)
            HintBar(model: model)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(isCovered)
        .accessibilityHidden(isCovered || !isShown)
        .overlay { cover }
        .clipShape(shape)
        // Not clipped: macOS cuts the blur itself, and the window's shadow follows that.
        .background { PanelBackground(isSolid: isSolid, isDense: true) }
        .opacity(isShown ? 1 : 0)
        .onChange(of: isShown, initial: true) { _, isShown in
            // Once it is drawn.
            if isShown { Task { onShow() } }
        }
        .task(id: model.hasLoaded) {
            isLate = false
            guard !model.hasLoaded, (try? await Task.sleep(for: patience)) != nil else { return }
            isLate = true
        }
        .environment(\.cardPictures, pictures)
        .environment(\.isPanelOpen, model.isOpen)
        .onChange(of: model.clips.map(\.id)) { old, new in forgetDeleted(Set(old).subtracting(new)) }
        .onChange(of: model.isOpen) { _, isOpen in
            if !isOpen { Task { await pictures.thumbnails.forgetAll() } }
        }
        .task(id: model.isOpen) {
            guard model.isOpen else { return }
            now = model.store.now()
            while (try? await Task.sleep(for: .seconds(60), tolerance: .seconds(5))) != nil { now = model.store.now() }
        }
    }

    @ViewBuilder private var cover: some View {
        if let form = model.form {
            // A new one for each dialog, or the field would keep the text of the last.
            PanelCover { DialogBox(form: form) }.id(ObjectIdentifier(form))
        } else if let quickLook, let clip = quickLook.clip {
            PanelCover(onClick: quickLook.close) { QuickLookBox(look: quickLook, clip: clip) }
        }
    }

    /// Drops the pictures of those of `ids` that were deleted. The others only aren't listed now.
    private func forgetDeleted(_ ids: Set<Int64>) {
        guard !ids.isEmpty else { return }
        Task { [pictures, store = model.store] in
            let there = (try? await store.clips(Array(ids))) ?? []
            await pictures.thumbnails.forget(ids.subtracting(there.map(\.id)))
        }
    }
}
