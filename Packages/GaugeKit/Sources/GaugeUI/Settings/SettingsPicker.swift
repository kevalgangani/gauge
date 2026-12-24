import SwiftUI

/// A settings row with a pop-up button: the label leading, the button trailing.
///
/// Use it instead of a bare `Picker` in a feature's settings.
/// A `.menu` picker outside a `Form` lays out its own label, and how it does so differs
/// between macOS releases; this row builds the `LabeledContent` itself and hides the
/// picker's label, so the layout is the same on every supported macOS. The picker keeps
/// the label for VoiceOver.
public struct SettingsPicker<Label: View, SelectionValue: Hashable, Content: View>: View {
    private let selection: Binding<SelectionValue>
    private let content: Content
    private let label: Label

    /// Creates a picker row.
    ///
    /// - Parameters:
    ///   - selection: The chosen value.
    ///   - content: The choices, each tagged with its value.
    ///   - label: The row's label, for example `Text("Top processes", bundle: .module)`.
    public init(
        selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label
    ) {
        self.selection = selection
        self.content = content()
        self.label = label()
    }

    /// The row.
    public var body: some View {
        LabeledContent {
            Picker(selection: selection) {
                content
            } label: {
                label
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        } label: {
            // The picker reads the label to VoiceOver; don't read it twice.
            label
                .accessibilityHidden(true)
        }
    }
}

extension SettingsPicker where Label == Text {
    /// Creates a picker row whose label is looked up in the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The row's label.
    ///   - selection: The chosen value.
    ///   - content: The choices, each tagged with its value.
    public init(
        _ titleKey: LocalizedStringKey, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content
    ) {
        self.init(selection: selection, content: content) { Text(titleKey) }
    }
}
