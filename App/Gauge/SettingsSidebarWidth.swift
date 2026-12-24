import SwiftUI

/// How wide the Settings window's sidebar is: as System Settings has it, and wider where a language needs
/// that for a page's name beside its switch.
enum SettingsSidebarWidth {
    static let standard: CGFloat = 214
    /// The most it takes; a longer name is cut.
    static let limit: CGFloat = 270
    /// What a row has besides the name: the icon, the switch and the room around them.
    private static let besidesName: CGFloat = 104
    /// How much wider the name of the selected row is, which macOS draws bolder.
    private static let selected: CGFloat = 1.07

    /// The sidebar's width for names of which the widest is `name` wide.
    static func fitting(name: CGFloat) -> CGFloat {
        min(max(standard, (name * selected + besidesName).rounded(.up)), limit)
    }

    /// Whether a name that wide is cut even so.
    static func cuts(name: CGFloat) -> Bool {
        name * selected + besidesName > limit
    }
}

extension View {
    /// Tells `action` how wide `name` is in this view's font, all of it, also where the name shown is cut.
    /// In the regular weight, also in the selected row, so selecting a page doesn't move the window.
    func measuringName(_ name: Text, _ action: @escaping (CGFloat) -> Void) -> some View {
        background(alignment: .leading) {
            name
                .fontWeight(.regular)
                .fixedSize()
                .onGeometryChange(for: CGFloat.self, of: \.size.width, action: action)
                .hidden()
                .accessibilityHidden(true)
        }
    }
}
