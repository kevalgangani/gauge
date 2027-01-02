import GaugeUI
import SwiftUI

/// The keys that matter most, what is wrong if anything is, and how many items there are.
struct HintBar: View {
    let model: PanelModel
    /// Speaks through VoiceOver, which is at the cards or in the search field.
    var announce: @MainActor (Spoken) -> Void = { $0.post() }
    /// Waits until whoever types in the search field has stopped.
    var rest: @MainActor () async -> Void = { try? await Task.sleep(for: .seconds(1)) }
    @State private var spoken = SpokenLine()

    private struct Hint: Identifiable {
        let id: String
        let name: LocalizedStringResource
    }

    /// What stands in place of the cards, for which words, and after how many failures: it can fail again.
    private struct Above: Equatable {
        let message: PanelMessage?
        let search: String
        let failures: Int
    }

    private static let click = String(localized: "⌘-click", bundle: .module)

    /// The most useful ones first: where there is little room, the last ones go.
    private var hints: [Hint] {
        let pastes = model.settings.pastes
        let paste = LocalizedStringResource("Paste", bundle: .clipboardFeature)
        let copy = LocalizedStringResource("Copy", bundle: .clipboardFeature)
        return [Hint(id: "↩", name: pastes ? paste : copy)] + (pastes ? [Hint(id: "⌘C", name: copy)] : []) + [
            Hint(id: "⇧↩", name: LocalizedStringResource("As Plain Text", bundle: .clipboardFeature)),
            Hint(id: "⌘1–9", name: LocalizedStringResource("Quick Paste", bundle: .clipboardFeature)),
            Hint(id: Self.click, name: LocalizedStringResource("Select Several", bundle: .clipboardFeature)),
        ]
    }

    var body: some View {
        let message = PanelMessage.forLine(of: model)
        HStack(spacing: 18) {
            ViewThatFits(in: .horizontal) {
                ForEach(Array(stride(from: hints.count, through: 0, by: -1)), id: \.self) { count in
                    row(hints.prefix(count))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let message {
                // What is wrong matters more than the keys.
                ViewThatFits(in: .horizontal) {
                    if message.showsDetailInLine { line(message, withDetail: true) }
                    line(message)
                }.layoutPriority(1)
            }
            HStack(spacing: 8) {
                actions
                if model.hasLoaded { count }
            }
        }
        .font(.callout)
        .foregroundStyle(.quiet)
        .lineLimit(1)
        .padding(EdgeInsets(top: 9, leading: 16, bottom: 11, trailing: 16))
        .onChange(of: SpokenLine.State(of: model), initial: true) { _, state in
            if let words = spoken.next(state) { announce(words) }
        }
        .task(
            id: Above(message: PanelMessage.above(in: model), search: model.search, failures: model.failures)
        ) {
            // Nobody knows before that whether this list is empty too.
            await model.settle()
            if PanelMessage.above(in: model) == .noMatches { await rest() }
            guard !Task.isCancelled, let words = spoken.nextAbove(SpokenLine.State(of: model)) else { return }
            announce(words)
        }
    }

    private func row(_ hints: ArraySlice<Hint>) -> some View {
        HStack(spacing: 18) {
            ForEach(hints) { keys($0.id, $0.name).accessibilityElement(children: .combine) }
        }
        .fixedSize()
    }

    /// The system's button for a bar, apart from the keys, which can't be clicked.
    private var actions: some View {
        Button {
            // VoiceOver presses it without an event.
            ClipMenu.open(for: model, in: NSApp.currentEvent?.window ?? NSApp.keyWindow)
        } label: {
            keys("⌘K", LocalizedStringResource("Actions", bundle: .clipboardFeature))
        }
        .buttonStyle(.accessoryBar)
        .disabled(model.selection.isEmpty)
        // Its own colors don't show that.
        .opacity(model.selection.isEmpty ? 0.4 : 1)
        .fixedSize()
        // It is higher than the line, which would move the cards.
        .padding(.vertical, -6)
    }

    private func keys(_ keys: String, _ name: LocalizedStringResource) -> some View {
        HStack(spacing: 5) {
            Text(verbatim: keys).fontWeight(.semibold).foregroundStyle(Color.primary)
            // Said again, as the button has a paler color of its own.
            Text(name).foregroundStyle(Color.quiet)
        }
    }

    private func line(_ message: PanelMessage, withDetail: Bool = false) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            HStack(spacing: 6) {
                Text(message.title).foregroundStyle(Color.primary)
                if withDetail, let detail = message.detail { Text(detail) }
            }
            .accessibilityElement(children: .combine)
            if let button = message.button {
                Button {
                    message.run(model)
                } label: {
                    Text(button)
                }.buttonStyle(.link).foregroundStyle(Color(nsColor: .linkColor)).padding(.leading, 4)
            }
            if message.canBeHidden { hideButton }
        }
        .fixedSize()
        .help(message.detail.map { Text($0) } ?? Text(verbatim: ""))
    }

    private var hideButton: some View {
        Button {
            model.recorder.hideFailedClearing()
        } label: {
            // No taller than the line, which would move the cards.
            Image(systemName: "xmark").imageScale(.small).frame(width: 20, height: 16).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(Text("Hide Message", bundle: .module))
        .accessibilityLabel(Text("Hide Message", bundle: .module))
    }

    private var count: some View {
        let selected = model.selection.count
        return Group {
            if selected > 1 {
                Text("\(selected) selected", bundle: .module)
            } else {
                Text("\(model.total) items", bundle: .module)
            }
        }
        .monospacedDigit()
        .fixedSize()
    }
}
