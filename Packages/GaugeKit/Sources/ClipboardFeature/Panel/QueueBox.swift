import GaugeUI
import SwiftUI

/// What is below the title of the queue's window: what comes next on top, and the buttons that paste it. As high as its
/// rows, or as the room it gets; then the rows scroll.
struct QueueBox: View {
    let queue: PasteQueue
    /// Makes the small pictures in the rows; nil where none are to be loaded.
    var pictures: CardPictures?
    @Environment(\.accessibilityReduceTransparency) private var isSolid

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if queue.entries.isEmpty { explanation } else { rows }
            if let refusal = queue.refusal, let text = Self.reason(refusal) { reason(text) }
            footer
        }
        .frame(width: QueuePanel.width)
        // Under the title too.
        .background { PanelBackground(isSolid: isSolid, isDense: true, fillsWindow: true).ignoresSafeArea() }
        // Its window never has the keyboard, and isn't out of use for that.
        .environment(\.controlActiveState, .key)
        .environment(\.cardPictures, pictures)
    }

    private var explanation: some View {
        Text("Copy items in any app and they line up here. Then paste them one after another.", bundle: .module)
            .font(.callout)
            .foregroundStyle(.quietOnGlass)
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
        // They would go on under the title.
        .clipped()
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
            .filesLeftOut, .lookingForFiles, .lookingForText, .notPasted, .restNotPasted, .failed, .notCleared:
            nil
        }
    }

    private func reason(_ text: LocalizedStringResource) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.quietOnGlass)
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

/// How many items there are, beside the title. Not all rows may be in sight. It isn't a part of the title, which macOS
/// draws too pale to be read in a window that never has the keyboard.
struct QueueCount: View {
    let queue: PasteQueue

    var body: some View {
        Text(queue.entries.count, format: .number)
            .monospacedDigit()
            .font(.callout)
            .foregroundStyle(.quietOnGlass)
            .accessibilityLabel(Text("\(queue.entries.count) items", bundle: .module))
            .opacity(queue.entries.isEmpty ? 0 : 1)
            .accessibilityHidden(queue.entries.isEmpty)
            // As high as the title bar, and with room for many.
            .frame(width: 60, height: QueuePanel.titleHeight, alignment: .trailing)
            .padding(.trailing, 14)
    }

    /// To be put into the title bar.
    static func beside(_ queue: PasteQueue) -> NSTitlebarAccessoryViewController {
        let controller = NSTitlebarAccessoryViewController()
        controller.view = NSHostingView(rootView: QueueCount(queue: queue))
        controller.view.setFrameSize(controller.view.fittingSize)
        controller.layoutAttribute = .trailing
        return controller
    }
}

extension ShapeStyle where Self == Color {
    /// As ``quiet``, for letters and symbols that lie on the blurred desktop itself. In light that is a middle gray
    /// over a black one, and still 4.5:1.
    static var quietOnGlass: Color { Color(nsColor: .labelColor).opacity(0.85) }
}

/// A button that is only a small symbol, for the queue's window, which never has the keyboard.
struct SmallButton: View {
    let symbolName: String
    let size: CGFloat
    /// What it does, for the tooltip and VoiceOver.
    let name: Text
    /// Whether it is drawn. It is there in any case, and VoiceOver and Voice Control have it.
    var isDrawn = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(.quietOnGlass)
                .opacity(isDrawn ? 1 : 0)
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .help(name)
        .accessibilityLabel(name)
    }
}
