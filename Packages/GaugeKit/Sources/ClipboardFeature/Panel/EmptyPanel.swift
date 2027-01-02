import SwiftUI

/// Why there are no cards, and what to do about it.
struct EmptyPanel: View {
    let model: PanelModel
    /// What is said. While another list is being read it stays as it was: nobody knows yet whether that one is empty.
    @State private var shown: PanelMessage?

    var body: some View {
        let message = PanelMessage.forEmptyList(of: model)
        ViewThatFits(in: .vertical) {
            if let shown {
                ContentUnavailableView {
                    Label {
                        Text(shown.title)
                    } icon: {
                        Image(systemName: shown.symbol)
                    }
                    .foregroundStyle(.quiet)
                } description: {
                    if let detail = shown.detail { Text(detail).foregroundStyle(.quiet) }
                } actions: {
                    button(of: shown)
                }
                // On a low screen without the picture.
                VStack(spacing: 3) {
                    VStack(spacing: 3) {
                        Text(shown.title).font(.headline)
                        if let detail = shown.detail { Text(detail).foregroundStyle(.quiet) }
                    }
                    .accessibilityElement(children: .combine)
                    button(of: shown).padding(.top, 7)
                }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: message) {
            await model.settle()
            if !Task.isCancelled { shown = message }
        }
    }

    @ViewBuilder private func button(of message: PanelMessage) -> some View {
        if let button = message.button {
            Button {
                message.run(model)
            } label: {
                Text(button)
            }
            // As large as in the dialogs: from macOS 26 on a capsule, like the controls in the top row.
            .controlSize(.large)
        }
    }
}
