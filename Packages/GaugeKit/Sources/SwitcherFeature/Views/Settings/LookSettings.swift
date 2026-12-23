import GaugeUI
import SwiftUI

/// How the panel looks and opens. Only what has an effect in the chosen layout is offered.
struct LookSettings: View {
    @Bindable var settings: SwitcherSettings

    /// The steps the wait can be set in. Less can't be felt.
    private static let delayStep = 25.0

    var body: some View {
        Section {
            LayoutTiles(selection: $settings.layout)
        } header: {
            Text("Layout", bundle: .module)
        }
        Section {
            size
            if settings.layout == .previews { grid } else { hints }
        } header: {
            Text("Size and contents", bundle: .module)
        }
        Section {
            SettingsPicker(selection: $settings.placement) {
                Text("With the pointer", bundle: .module).tag(PanelPlacement.pointer)
                Text("With the menu bar", bundle: .module).tag(PanelPlacement.menuBar)
                Text("With the window in use", bundle: .module).tag(PanelPlacement.activeWindow)
            } label: {
                Text("Open on the display", bundle: .module)
            }
            delay
            Toggle(isOn: $settings.ignoresHover) {
                Text("Ignore the pointer until it clicks", bundle: .module)
                Text("Moving it over an entry doesn't highlight that entry.", bundle: .module)
            }
        } header: {
            Text("Opening", bundle: .module)
        }
    }

    private var size: some View {
        Picker(selection: $settings.previewSize) {
            Text("Small", bundle: .module).tag(PreviewSize.small)
            Text("Normal", bundle: .module).tag(PreviewSize.normal)
            Text("Large", bundle: .module).tag(PreviewSize.large)
            Text("Extra Large", bundle: .module).tag(PreviewSize.extraLarge)
        } label: {
            Text("Size", bundle: .module)
        }
        .pickerStyle(.segmented)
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

    /// The shared row has one line of title, so the explanation is part of it.
    private var delay: some View {
        let title = Text("Wait before opening", bundle: .module)
        let detail = Text("Letting go sooner switches without showing anything.", bundle: .module)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        return SliderRow(
            title: Text("\(title)\n\(detail)", bundle: .module), value: delayValue,
            in: 0...Double(SwitcherSettings.appearanceDelays.upperBound), step: Self.delayStep, text: delayText)
    }

    /// The wait as the row shows it.
    var delayText: String {
        settings.appearanceDelay == 0
            ? String(localized: "None", bundle: .module)
            : String(localized: "\(settings.appearanceDelay) ms", bundle: .module)
    }

    private var delayValue: Binding<Double> {
        Binding(get: { Double(settings.appearanceDelay) }, set: { settings.appearanceDelay = Int($0) })
    }
}
