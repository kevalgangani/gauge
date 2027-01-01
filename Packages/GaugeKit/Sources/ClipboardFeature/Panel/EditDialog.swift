import SwiftUI

/// Changing a text. Return is a new line there, and ⌘Return saves.
struct EditDialog: View {
    let form: DialogForm
    let kind: ClipKind

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: CardText.name(of: kind)).foregroundStyle(.quiet).accessibilityHidden(true)
            Group {
                if let text = form.text {
                    PlainText(
                        text: text, label: CardText.name(of: kind), isCode: CardText.looksLikeCode(text),
                        isLocked: form.isLocked, onTooLong: form.refusePaste, onChange: { form.text = $0 })
                } else {
                    Color(nsColor: .textBackgroundColor)
                }
            }
            .frame(minHeight: 44, idealHeight: 124, maxHeight: 124)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.accentColor.opacity(0.7))
            }
            if form.hint != nil { DialogHintLine(hint: form.hint).padding(.top, 2) }
        }
    }
}
