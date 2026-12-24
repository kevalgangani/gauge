import SwiftUI

/// How wide the Settings window's sidebar is: as System Settings has it, and wider where a language needs
/// that for a page's name beside its switch.
enum SettingsSidebarWidth {
    static let standard: CGFloat = 214
    /// The most it takes; a longer name is cut.
    static let limit: CGFloat = 300
    /// What a row has besides the name: the icon, the switch and the room around them.
    private static let besidesName: CGFloat = 104
    /// How much wider the name of the selected row is, which macOS draws bolder.
    private static let selected: CGFloat = 1.07

    /// The sidebar's width for names of which the widest is `name` wide.
    static func fitting(name: CGFloat) -> CGFloat {
        min(max(standard, (name * selected + besidesName).rounded(.up)), limit)
    }

    /// Gives the sidebar of the split view in `content` the width `width`. The split view saves its width
    /// and restores it, so a wider one for another language would stay: it saves none from here on.
    @MainActor static func hold(_ width: CGFloat, in content: NSView) {
        guard let split = splitView(in: content), let sidebar = split.arrangedSubviews.first else { return }
        split.autosaveName = nil
        if abs(sidebar.frame.width - width) > 0.5 { split.setPosition(width, ofDividerAt: 0) }
    }

    @MainActor private static func splitView(in view: NSView) -> NSSplitView? {
        view as? NSSplitView ?? view.subviews.lazy.compactMap(splitView).first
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
