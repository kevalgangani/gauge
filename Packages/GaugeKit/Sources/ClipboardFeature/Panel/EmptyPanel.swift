import SwiftUI

/// Why there are no cards, and what to do about it.
struct EmptyPanel: View {
    let model: PanelModel
    /// What is said. While another list is being read it stays as it was: nobody knows yet whether that one is empty.
    @State private var shown: PanelMessage?

    var body: some View {
        let message = PanelMessage.forEmptyList(of: model)
        VStack(spacing: 3) {
            if let shown {
                VStack(spacing: 3) {
                    Text(shown.title).font(.system(size: 15, weight: .semibold))
                    if let detail = shown.detail {
                        Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
                if let button = shown.button {
                    Button {
                        shown.run(model)
                    } label: {
                        Text(button)
                    }.padding(.top, 7)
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
}
