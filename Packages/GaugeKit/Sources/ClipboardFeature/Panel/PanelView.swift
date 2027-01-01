import SwiftUI

/// Everything in the panel: the top row, the cards or why there are none, and the keys.
struct PanelView: View {
    private static let radius: CGFloat = 16

    let model: PanelModel
    @Binding private var isQueueOpen: Bool
    private let openSettings: () -> Void

    @State private var pictures: CardPictures
    /// What the times on the cards are counted from.
    @State private var now: Date

    /// `isQueueOpen`: whether the queue's box is open, which the button beside the types says and changes.
    /// `openSettings` opens Clipboard's page in Settings.
    init(
        model: PanelModel, isQueueOpen: Binding<Bool> = .constant(false), openSettings: @escaping () -> Void = {}
    ) {
        self.model = model
        _isQueueOpen = isQueueOpen
        self.openSettings = openSettings
        _pictures = State(initialValue: CardPictures(store: model.store, icons: AppIcons()))
        _now = State(initialValue: model.store.now())
    }

    var body: some View {
        VStack(spacing: 0) {
            TopRow(model: model, isQueueOpen: $isQueueOpen, openSettings: openSettings)
            Group {
                if model.clips.isEmpty { EmptyPanel(model: model) } else { CardStrip(model: model, now: now) }
            }
            .frame(maxHeight: .infinity)
            HintBar(model: model)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { PanelGround(radius: Self.radius) }
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        .environment(\.cardPictures, pictures)
        .environment(\.isPanelOpen, model.isOpen)
        .task(id: model.isOpen) {
            guard model.isOpen else { return }
            now = model.store.now()
            while (try? await Task.sleep(for: .seconds(60), tolerance: .seconds(5))) != nil { now = model.store.now() }
        }
    }
}

// MARK: - To be replaced

/// What the panel's parts lie on. TODO(Task 10): `PanelBackground(isSolid:)` takes its place, once that is in GaugeUI.
private struct PanelGround: View {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var isSolid

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if isSolid { shape.fill(Color(nsColor: .windowBackgroundColor)) } else { shape.fill(.regularMaterial) }
        }
        .overlay { shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}
