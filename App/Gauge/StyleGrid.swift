import GaugeUI
import SwiftUI

/// The styles a menu bar item can take, as pictures of the item drawn in each.
struct StyleGrid: View {
    let choices: [StyleChoice]
    let selected: StyleChoice?
    /// The ids of choices that can't be picked now.
    let unavailable: Set<String>
    let columns: Int
    let preview: (StyleChoice) -> AnyView
    let pick: (StyleChoice) -> Void

    init(
        choices: [StyleChoice], selected: StyleChoice?, unavailable: Set<String> = [], columns: Int = 6,
        preview: @escaping (StyleChoice) -> AnyView, pick: @escaping (StyleChoice) -> Void
    ) {
        self.choices = choices
        self.selected = selected
        self.unavailable = unavailable
        self.columns = columns
        self.preview = preview
        self.pick = pick
    }

    var body: some View {
        PicturePicker(
            Text("Style"), choices: choices, selected: selected?.id, unavailable: unavailable, columns: columns,
            name: { Text($0.name) }, select: pick, picture: preview)
    }
}
