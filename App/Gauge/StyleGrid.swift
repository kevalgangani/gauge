import GaugeCore
import GaugeUI
import SwiftUI

/// The styles a menu bar item or a reading of Combined can take, as pictures of the item drawn in each.
struct StyleGrid: View {
    let model: SettingsModel
    let choices: [StyleChoice]
    let selected: StyleChoice?
    /// The ids of choices that can't be picked now.
    var unavailable: Set<String> = []
    var columns = 6
    let pick: (StyleChoice) -> Void

    var body: some View {
        PicturePicker(
            Text("Style"), choices: choices, selected: selected?.id, unavailable: unavailable, columns: columns,
            name: { Text($0.name) }, select: pick, picture: picture)
    }

    /// The item in `choice` with the standard look, live.
    @ViewBuilder private func picture(_ choice: StyleChoice) -> some View {
        if let item = model.entry(id: choice.itemID)?.item {
            LiveMenuBarLabel(item: item, options: options(of: item, in: choice)).settingsPicture()
        }
    }

    private func options(of item: MenuBarItem, in choice: StyleChoice) -> MenuBarOptions {
        var options = model.options(item)
        options.style = choice.style
        options.showValue = false
        options.appearance = .standard
        return options
    }
}

extension LiveMenuBarLabel {
    /// The label at its size in the menu bar, for a picture of it in Settings.
    func settingsPicture() -> some View {
        fixedSize().font(.system(size: MenuBarPreview.fontSize))
    }
}
