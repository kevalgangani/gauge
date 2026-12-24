import SwiftUI

/// A settings row that records a global shortcut: its name leading, the recorder trailing.
///
/// A free shortcut is saved, and works, as soon as it is recorded. One that something else in
/// Gauge uses is refused: the row says by what, and the recorder goes back to the shortcut in use.
public struct ShortcutRow: View {
    private let title: LocalizedStringResource
    private let detail: LocalizedStringResource?
    private let model: HotkeyEditModel

    /// Creates the row. `title` says what the shortcut does, `detail` explains it in a second
    /// line, and `model` is the hotkey it edits. Keep the model in `@State`, so it isn't made
    /// again on every redraw.
    public init(title: LocalizedStringResource, detail: LocalizedStringResource? = nil, model: HotkeyEditModel) {
        self.title = title
        self.detail = detail
        self.model = model
    }

    /// The row.
    public var body: some View {
        LabeledContent {
            HotkeyRecorder(model: model)
                .accessibilityLabel(Text(title))
        } label: {
            // The recorder reads the title to VoiceOver; don't read it twice.
            Text(title).accessibilityHidden(true)
            if let detail { Text(detail) }
            if let refusal = model.refusal {
                Text(verbatim: refusal).foregroundStyle(.red)
            }
        }
        .onChange(of: model.refusal) { _, refusal in
            // The message appears away from the field VoiceOver is on.
            if let refusal { AccessibilityNotification.Announcement(refusal).post() }
        }
    }
}

/// Shortcut rows for Xcode previews: one with a shortcut, one without and one that was refused. Their
/// words are made at run time, as a literal would be handed to the translators.
struct ShortcutRowSample: View {
    /// Keeps hotkeys in memory, so a preview never changes the app's.
    private final class Store: HotkeyStoring {
        private var hotkeys = [
            "cpu": Hotkey(carbonKeyCode: 8, carbonModifiers: 6144),
            "memory": Hotkey(carbonKeyCode: 46, carbonModifiers: 6144),
        ]

        func hotkey(named name: String) -> Hotkey? { hotkeys[name] }
        func setHotkey(_ hotkey: Hotkey?, named name: String) { hotkeys[name] = hotkey }
    }

    @State private var models: [HotkeyEditModel]

    init() {
        let store = Store()
        // not a text: a preview's.
        let titles = ["cpu": "CPU", "gpu": "GPU", "memory": "Memory"]
        let models = ["cpu", "gpu", "memory"].map { name in
            HotkeyEditModel(
                name: name, otherNames: Array(titles.keys), store: store,
                // not a text: a preview's.
                refusalText: { "\($0.displayText) already opens the \(titles[$1] ?? $1) dropdown." })
        }
        models[2].recordAndSave(store.hotkey(named: "cpu"))
        _models = State(initialValue: models)
    }

    private static func made(_ text: String) -> LocalizedStringResource {
        LocalizedStringResource(String.LocalizationValue(text))
    }

    var body: some View {
        Form {
            ShortcutRow(
                // not a text: a preview's.
                title: Self.made("Shortcut"),
                // not a text: a preview's.
                detail: Self.made("Opens this dropdown from any app."), model: models[0])
            ShortcutRow(title: Self.made("GPU"), model: models[1])
            // not a text: a preview's.
            ShortcutRow(title: Self.made("Memory"), model: models[2])
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview("Shortcut rows") { ShortcutRowSample().frame(width: 648) }
