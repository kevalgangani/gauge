import GaugeUI
import SwiftUI

/// How the panel looks and behaves. Only what has an effect in the chosen layout is offered.
struct LookSettings: View {
    @Bindable var settings: SwitcherSettings

    /// The steps the wait can be set in. Less can't be felt.
    private static let delayStep = 25.0

    var body: some View {
        Section {
            SettingsPicker(selection: $settings.layout) {
                Text("Pictures of windows", bundle: .module).tag(SwitcherLayout.previews)
                Text("App icons and pictures", bundle: .module).tag(SwitcherLayout.icons)
                Text("App icons and titles", bundle: .module).tag(SwitcherLayout.simple)
            } label: {
                Text("Layout", bundle: .module)
            }
            SettingsPicker(selection: $settings.previewSize) {
                Text("Small", bundle: .module).tag(PreviewSize.small)
                Text("Normal", bundle: .module).tag(PreviewSize.normal)
                Text("Large", bundle: .module).tag(PreviewSize.large)
                Text("Extra Large", bundle: .module).tag(PreviewSize.extraLarge)
            } label: {
                Text("Size", bundle: .module)
            }
            if settings.layout == .previews { grid } else { hints }
            SettingsPicker(selection: $settings.placement) {
                Text("With the pointer", bundle: .module).tag(PanelPlacement.pointer)
                Text("With the menu bar", bundle: .module).tag(PanelPlacement.menuBar)
                Text("With the window in use", bundle: .module).tag(PanelPlacement.activeWindow)
            } label: {
                Text("Open on the display", bundle: .module)
            }
            delay
            Toggle(isOn: $settings.instantSelection) {
                Text("Move the highlight without animation", bundle: .module)
            }
            Toggle(isOn: $settings.ignoresHover) {
                Text("Ignore the pointer until it clicks", bundle: .module)
                Text("Moving it over an entry doesn't highlight that entry.", bundle: .module)
            }
        } header: {
            Text("Appearance", bundle: .module)
        }
    }

    @ViewBuilder private var grid: some View {
        SettingsPicker(selection: $settings.maximumColumns) {
            Text("Automatic", bundle: .module).tag(0)
            ForEach(SwitcherSettings.columnChoices, id: \.self) { Text($0, format: .number).tag($0) }
        } label: {
            Text("Most windows in a row", bundle: .module)
        }
        Toggle(isOn: $settings.minimalPreviews) {
            Text("Show only the pictures", bundle: .module)
            Text("Leaves out titles, app names and icons.", bundle: .module)
        }
    }

    private var hints: some View {
        Toggle(isOn: $settings.showsHints) {
            Text("Show which keys can be used", bundle: .module)
        }
    }

    private var delay: some View {
        LabeledContent {
            HStack {
                Slider(
                    value: delayValue, in: 0...Double(SwitcherSettings.appearanceDelays.upperBound),
                    step: Self.delayStep
                )
                .frame(maxWidth: 180)
                .accessibilityLabel(Text("Wait before opening", bundle: .module))
                .accessibilityValue(delayText)
                delayText
                    .monospacedDigit()
                    .frame(minWidth: 52, alignment: .trailing)
            }
        } label: {
            Text("Wait before opening", bundle: .module)
            Text("Letting go sooner switches without showing anything.", bundle: .module)
        }
    }

    private var delayText: Text {
        settings.appearanceDelay == 0
            ? Text("None", bundle: .module) : Text("\(settings.appearanceDelay) ms", bundle: .module)
    }

    private var delayValue: Binding<Double> {
        Binding(get: { Double(settings.appearanceDelay) }, set: { settings.appearanceDelay = Int($0) })
    }
}
