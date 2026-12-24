import AppKit
import SwiftUI

/// A volume shown as a percent that turns into a field when clicked, for typing an exact value.
///
/// The field opens with the number selected, so typing replaces it. It takes "140" or "140%",
/// with the locale's decimal separator, clamped to `0...maximum` percent. Return or clicking
/// away sets it; Escape puts it back. Text that isn't a number beeps and stays for correction.
struct SoundPercentField: View {
    /// The volume, 1 being 100%.
    let value: Double
    /// The highest percent accepted.
    let maximum: Double
    /// The text shown while not editing (the percent, or "Muted").
    let text: String
    /// What VoiceOver calls it.
    let label: Text
    /// Sets a typed volume, 1 being 100%.
    let onCommit: (Double) -> Void

    /// What a text that isn't a number does; tests keep it quiet.
    static var signalsMistake: () -> Void = { NSSound.beep() }

    @State private var typed = ""
    /// Whether anything was typed since the field opened. If not, closing it sets nothing.
    @State private var hasTyped = false
    @State private var isEditing = false
    @FocusState private var isFocused: Bool

    var body: some View {
        if isEditing {
            TextField(text: typing) { label }
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .labelsHidden()
                .frame(width: 52)
                .focused($isFocused)
                .onSubmit(commit)
                .onExitCommand { isEditing = false }
                // The slider or something else changed it: the number here is old.
                .onChange(of: value) { isEditing = false }
                .onChange(of: isFocused) { _, focused in if !focused, isEditing { commit() } }
                .onAppear { DispatchQueue.main.async { isFocused = true } }
        } else {
            Button {
                typed = Self.number(value * 100)
                hasTyped = false
                isEditing = true
            } label: {
                Text(verbatim: text).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(Text("Click to type a volume", bundle: .module))
            .accessibilityLabel(label)
            .accessibilityValue(Text(verbatim: text))
        }
    }

    /// Notes at once that something was typed. On a busy Mac Return can follow before anything is drawn.
    private var typing: Binding<String> {
        Binding(
            get: { typed },
            set: { text in
                if text != typed { hasTyped = true }
                typed = text
            })
    }

    private func commit() {
        guard hasTyped else {
            isEditing = false
            return
        }
        guard let percent = Self.percent(from: typed) else {
            Self.signalsMistake()
            return
        }
        isEditing = false
        let unchanged = Self.percent(from: Self.number(value * 100)) == percent
        onCommit(unchanged ? value : min(max(percent, 0), maximum) / 100)
    }

    /// The percent in `text`, or nil if it isn't a number: an optional "%" and the locale's
    /// decimal separator are accepted.
    nonisolated static func percent(from text: String, locale: Locale = .autoupdatingCurrent) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let number = trimmed.hasSuffix("%") ? String(trimmed.dropLast()) : trimmed
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        guard let value = formatter.number(from: number.trimmingCharacters(in: .whitespaces))?.doubleValue,
            value.isFinite
        else { return nil }
        return value
    }

    private static func number(_ percent: Double) -> String {
        percent.formatted(.number.precision(.fractionLength(0...1)))
    }
}
