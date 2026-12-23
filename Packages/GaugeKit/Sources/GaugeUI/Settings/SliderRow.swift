import SwiftUI

/// A settings row with a slider: the title leading, the slider and its value trailing.
public struct SliderRow: View {
    private let title: Text
    private let detail: Text?
    private let value: Binding<Double>
    private let range: ClosedRange<Double>
    private let step: Double
    private let text: String
    private let onEnd: () -> Void

    @State private var isDragging = false

    /// Creates a slider row.
    ///
    /// - Parameters:
    ///   - title: What the slider sets, for example `Text("Limit", bundle: .module)`.
    ///   - detail: A line below the title that explains it; `nil` for none.
    ///   - value: The value, written at every step of a drag.
    ///   - range: The values the slider reaches.
    ///   - step: The distance between two of them.
    ///   - text: The value as the row shows it and VoiceOver reads it, for example "90%".
    ///   - onEnd: Called when a drag ends, and at once for a change made without one (with the
    ///     arrow keys or VoiceOver). Do here what is too much for every step of a drag.
    public init(
        title: Text, detail: Text? = nil, value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
        text: String, onEnd: @escaping () -> Void = {}
    ) {
        self.title = title
        self.detail = detail
        self.value = value
        self.range = range
        self.step = step
        self.text = text
        self.onEnd = onEnd
    }

    /// The row.
    public var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                Slider(value: reportingValue, in: range, step: step) {
                    title
                } onEditingChanged: { isEditing in
                    isDragging = isEditing
                    if !isEditing { onEnd() }
                }
                .labelsHidden()
                .frame(maxWidth: Self.sliderWidth)
                .accessibilityValue(Text(verbatim: text))
                Text(verbatim: text)
                    .monospacedDigit()
                    .frame(minWidth: Self.textWidth, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        } label: {
            // The slider reads the title to VoiceOver; don't read it twice.
            title.accessibilityHidden(true)
            detail
        }
    }

    /// The value, calling `onEnd` for each change that no drag will end.
    private var reportingValue: Binding<Double> {
        Binding(
            get: { value.wrappedValue },
            set: { newValue in
                value.wrappedValue = newValue
                if !isDragging { onEnd() }
            })
    }

    private static let sliderWidth: CGFloat = 220
    /// Room for the longest usual value, so the slider doesn't move as it changes.
    private static let textWidth: CGFloat = 52
}
