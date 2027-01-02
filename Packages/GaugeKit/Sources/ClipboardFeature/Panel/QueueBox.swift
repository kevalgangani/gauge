import GaugeUI
import SwiftUI

/// The queue as the user sees it: what comes next on top, and the buttons that paste it. As high as its rows, or as
/// the room it gets; then the rows scroll.
struct QueueBox: View {
    let queue: PasteQueue
    /// Makes the small pictures in the rows; nil where none are to be loaded.
    var pictures: CardPictures?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if queue.entries.isEmpty { explanation } else { rows }
            if let refusal = queue.refusal, let text = Self.reason(refusal) { reason(text) }
            footer
        }
        .frame(width: QueuePanel.width)
        .background { QueueBoxBackground() }
        // Its window never has the keyboard, and isn't out of use for that.
        .environment(\.controlActiveState, .key)
        .environment(\.cardPictures, pictures)
    }

    private var header: some View {
        HStack {
            Text("Paste queue", bundle: .module).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
            // Not all rows may be in sight.
            if !queue.entries.isEmpty {
                Text(queue.entries.count, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("\(queue.entries.count) items", bundle: .module))
            }
            Spacer()
            SmallButton(symbolName: "xmark", size: 11, name: Text("Close queue", bundle: .module)) {
                queue.isOpen = false
            }
        }
        .padding(EdgeInsets(top: 8, leading: 14, bottom: 5, trailing: 9))
    }

    private var explanation: some View {
        Text("Copy items in any app and they line up here. Then paste them one after another.", bundle: .module)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
    }

    private var rows: some View {
        let entries = queue.entries
        return ScrollView {
            DraggableRows(ids: entries.map(\.id.uuidString), rowHeight: QueueRow.height, hasLines: false) { id in
                if let place = entries.firstIndex(where: { $0.id.uuidString == id }) {
                    QueueRow(queue: queue, entry: entries[place], place: place)
                }
            }
            .onMoveRow { id, index in
                guard let place = queue.entries.firstIndex(where: { $0.id.uuidString == id }) else { return }
                queue.move(from: [place], to: index > place ? index + 1 : index)
            }
            .padding(.horizontal, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: CGFloat(entries.count) * QueueRow.height)
    }

    /// Why all of them can't be pasted now.
    private static func reason(_ refusal: ClipboardNotice) -> LocalizedStringResource? {
        switch refusal {
        case .needsAccessibility:
            LocalizedStringResource(
                """
                Gauge can't paste these together yet. Allow it in System Settings, under \(AccessibilityList.name).
                """, bundle: .clipboardFeature)
        case .notTogether:
            LocalizedStringResource(
                "These can't be pasted together right now. Paste them one at a time.", bundle: .clipboardFeature)
        case .copied, .copiedInPart, .notCopiedTogether, .hidden, .oneAtATime, .notEditable, .filesGone, .diskIsSilent,
            .filesLeftOut, .lookingForFiles, .notPasted, .restNotPasted, .failed, .notCleared:
            nil
        }
    }

    private func reason(_ text: LocalizedStringResource) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 8, leading: 14, bottom: 0, trailing: 14))
    }

    // MARK: Buttons

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                next
                all
                Spacer(minLength: 0)
                clear
            }
            // In some languages they are too long for one line.
            VStack(alignment: .leading, spacing: 8) {
                next
                HStack(spacing: 8) {
                    all
                    Spacer(minLength: 0)
                    clear
                }
            }
        }
        .disabled(queue.entries.isEmpty)
        .padding(EdgeInsets(top: 9, leading: 12, bottom: 12, trailing: 12))
    }

    private var next: some View {
        Button {
            queue.press()
        } label: {
            Text("Paste Next", bundle: .module)
        }
        .buttonStyle(.borderedProminent)
    }

    private var all: some View {
        Button {
            queue.press(all: true)
        } label: {
            Text("Paste All", bundle: .module)
        }
        .disabled(queue.refusal != nil)
    }

    private var clear: some View {
        Button {
            queue.clear()
        } label: {
            Text("Clear", bundle: .module)
        }
        .help(Text("Empty the queue. The items stay in the history.", bundle: .module))
    }
}

/// What the box lies on. Made simple for now: `PanelBackground` takes its place once that is in GaugeUI.
private struct QueueBoxBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var isSolid

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        shape
            .fill(isSolid ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor)) : AnyShapeStyle(.regularMaterial))
            .overlay { shape.strokeBorder(.separator) }
            .accessibilityHidden(true)
    }
}

/// A button that is only a small symbol.
struct SmallButton: View {
    let symbolName: String
    let size: CGFloat
    /// What it does, for the tooltip and VoiceOver.
    let name: Text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: size, weight: .medium))
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .help(name)
        .accessibilityLabel(name)
    }
}
