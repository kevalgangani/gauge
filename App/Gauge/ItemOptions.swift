import GaugeCore
import GaugeUI
import SwiftUI

/// Whose look ``ItemOptions`` changes.
enum ItemOptionsTarget {
    /// A menu bar instance, by its id.
    case instance(String)
    /// A reading of the Combined item, by ``CombinedSettingsModel/Reading/id``, which stays the
    /// same when its style changes.
    case reading(String)
}

/// How one menu bar item or Combined reading looks beyond its style, as rows for a form: its
/// colour, and what else its style has.
struct ItemOptions: View {
    let model: SettingsModel
    let target: ItemOptionsTarget

    /// One option.
    enum Row: String, Identifiable {
        case color = "Colour"
        case textSize = "Text size"
        case weight = "Weight"
        case width = "Width"
        case showsValue = "Show value"  // not a text: the row's id.

        var id: Self { self }

        /// The options an item drawn in `style` has.
        static func rows(for style: MenuBarStyle) -> [Row] {
            guard style.showsOptionalValue else { return [.color, .textSize, .weight] }
            return style == .graph || style == .histogram ? [.color, .width, .showsValue] : [.color, .showsValue]
        }
    }

    var body: some View {
        if let look = ItemLook(model: model, target: target) {
            ForEach(Row.rows(for: look.options.style)) { row in
                switch row {
                case .color: colorRows(look)
                case .textSize: textSizeRow(look)
                case .weight: weightRow(look)
                case .width: widthRow(look)
                case .showsValue: Toggle("Show the value next to it", isOn: look.showsValue)
                }
            }
        }
    }

    @ViewBuilder private func colorRows(_ look: ItemLook) -> some View {
        SettingsPicker("Colour", selection: look.hasCustomColor) {
            Text("Automatic").tag(false)
            Text("Custom").tag(true)
        }
        if look.options.appearance.color != nil {
            LabeledContent {
                // Going back to the standard colour is Automatic, which has no well.
                ColorWell("Custom colour", color: look.color, standard: .primary)
            } label: {
                Text("Custom colour").accessibilityHidden(true)
            }
        }
    }

    private func textSizeRow(_ look: ItemLook) -> some View {
        Picker("Text size", selection: look.binding(\.textSize)) {
            Text("Small").tag(MenuBarTextSize.small)
            Text(LocalizedStringResource("text.size.regular", defaultValue: "Regular")).tag(MenuBarTextSize.regular)
        }
        .pickerStyle(.segmented)
    }

    private func weightRow(_ look: ItemLook) -> some View {
        Picker("Weight", selection: look.weight) {
            Text(LocalizedStringResource("text.weight.regular", defaultValue: "Regular")).tag(MenuBarTextWeight.regular)
            Text(LocalizedStringResource("text.weight.medium", defaultValue: "Medium")).tag(MenuBarTextWeight.medium)
            Text("Semibold").tag(MenuBarTextWeight.semibold)
        }
        .pickerStyle(.segmented)
    }

    private func widthRow(_ look: ItemLook) -> some View {
        Picker("Width", selection: look.binding(\.graphWidth)) {
            Text(LocalizedStringResource("graph.width.narrow", defaultValue: "Narrow")).tag(MenuBarGraphWidth.narrow)
            Text(LocalizedStringResource("graph.width.regular", defaultValue: "Regular")).tag(MenuBarGraphWidth.regular)
            Text(LocalizedStringResource("graph.width.wide", defaultValue: "Wide")).tag(MenuBarGraphWidth.wide)
        }
        .pickerStyle(.segmented)
    }
}

/// Puts everything ``ItemOptions`` changes back to the standard look; the style stays.
struct ItemOptionsResetButton: View {
    let model: SettingsModel
    let target: ItemOptionsTarget

    var body: some View {
        let look = ItemLook(model: model, target: target)
        Button("Reset") { look?.reset() }
            .disabled(look?.isStandard ?? true)
    }
}

/// The look of an instance or a reading as saved now, and how to change it.
@MainActor
private struct ItemLook {
    let options: MenuBarOptions
    private let model: SettingsModel
    private let place: Place

    /// Where the look is saved.
    private enum Place {
        case instance(String)
        /// The entry's id, which is its settings key.
        case entry(String)
    }

    /// Nil when the instance or reading is gone.
    init?(model: SettingsModel, target: ItemOptionsTarget) {
        let place: Place
        let options: MenuBarOptions?
        switch target {
        case .instance(let id):
            place = .instance(id)
            options = model.options(instanceID: id)
        case .reading(let id):
            guard let reading = model.combined.readings.first(where: { $0.id == id }) else { return nil }
            place = .entry(reading.entryID)
            options = reading.label.options
        }
        guard let options else { return nil }
        self.options = options
        self.model = model
        self.place = place
    }

    var isStandard: Bool { !options.showValue && options.appearance == .standard }

    func reset() {
        switch place {
        case .instance(let id): model.resetOptions(instanceID: id)
        case .entry(let id): model.combined.resetOptions(entryID: id)
        }
    }

    var showsValue: Binding<Bool> {
        Binding(
            get: { options.showValue },
            set: { isOn in
                switch place {
                case .instance(let id): model.setShowValue(isOn, instanceID: id)
                case .entry(let id): model.combined.setShowValue(isOn, entryID: id)
                }
            })
    }

    func binding<Value>(_ keyPath: WritableKeyPath<MenuBarAppearance, Value>) -> Binding<Value> {
        Binding(get: { options.appearance[keyPath: keyPath] }, set: { change(keyPath, to: $0) })
    }

    /// The chosen weight, or the style's own; choosing the style's own clears the choice.
    var weight: Binding<MenuBarTextWeight> {
        let own: MenuBarTextWeight = options.style == .labelValue || options.style == .stack ? .semibold : .regular
        return Binding(
            get: { options.appearance.textWeight ?? own },
            set: { change(\.textWeight, to: $0 == own ? nil : $0) })
    }

    /// The colour a newly chosen custom colour starts as.
    private static let initialColor = RGBAColor(red: 0, green: 0.48, blue: 1)

    var hasCustomColor: Binding<Bool> {
        Binding(
            get: { options.appearance.color != nil },
            set: { change(\.color, to: $0 ? options.appearance.color ?? Self.initialColor : nil) })
    }

    var color: Binding<RGBAColor?> {
        Binding(
            get: { options.appearance.color },
            set: { color in
                change(\.color, to: color, isOneOfMany: true)
                model.updateMenuBarWhenSettled()
            })
    }

    private func change<Value>(
        _ keyPath: WritableKeyPath<MenuBarAppearance, Value>, to value: Value, isOneOfMany: Bool = false
    ) {
        var appearance = options.appearance
        appearance[keyPath: keyPath] = value
        switch place {
        case .instance(let id):
            model.setAppearance(appearance, instanceID: id, updatesMenuBar: !isOneOfMany)
        case .entry(let id):
            model.combined.setAppearance(appearance, entryID: id, updatesMenuBar: !isOneOfMany)
        }
    }
}
