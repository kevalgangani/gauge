import SwiftUI

/// Changing a text. Return is a new line there, and ⌘Return saves.
struct EditDialog: View {
    let form: DialogForm
    let kind: ClipKind

    @Environment(\.colorSchemeContrast) private var contrast

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: PlainText.radius, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: CardText.name(of: kind)).foregroundStyle(.quiet).dialogText().accessibilityHidden(true)
            Group {
                if let text = form.text {
                    PlainText(
                        text: text, label: CardText.name(of: kind), isCode: CardText.looksLikeCode(text),
                        isLocked: form.isLocked, onTooLong: form.refusePaste, onChange: { form.text = $0 })
                } else {
                    Color(nsColor: .textBackgroundColor).clipShape(shape)
                }
            }
            .frame(minHeight: 44, idealHeight: 124, maxHeight: 124)
            .overlay {
                // As that of a system field. The ring around it is the system's, see ``PlainText``: clipped here, it
                // would be cut off.
                shape.strokeBorder(contrast == .increased ? Color.primary : Color(nsColor: .separatorColor))
                    .allowsHitTesting(false)
            }
            if form.hint != nil { DialogHintLine(hint: form.hint).padding(.top, 2) }
        }
    }
}
