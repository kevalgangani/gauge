import GaugeCore
import GaugeUI
import SwiftUI

/// The sidebar of the Settings window: General, one row per module and one for the Combined item, one per
/// tool, each with its on/off switch, and About.
///
/// It is a view of its own so that it isn't drawn again when only the page's tab changes.
struct SettingsSidebar: View {
    private typealias Page = SettingsDestination.Page

    let model: SettingsModel
    let appSwitcher: any SettingsTool
    let copyText: (any SettingsTool)?
    let clipboard: (any SettingsTool)?
    /// How wide each name that stands beside a switch is, in the font its row has.
    @Binding var nameWidths: [String: CGFloat]
    @FocusState private var isSidebarFocused: Bool
    /// Whether the sidebar had keyboard focus when the app was last deactivated.
    @State private var sidebarHadFocus = true
    @Environment(\.appearsActive) private var appearsActive

    private var longestName: CGFloat { nameWidths.values.max() ?? 0 }

    var body: some View {
        List(selection: sidebarSelection) {
            row(.general)
                .explained(by: .general)
                .tag(Page.general)
            Section("Modules") {
                ForEach(model.sidebarModules) { module in
                    switchRow(.module(module.feature), isOn: moduleBinding(module.id))
                        .tag(Page.module(module.id))
                }
                switchRow(.combined, isOn: combinedBinding)
                    .tag(Page.combined)
            }
            Section("Tools") {
                switchRow(.appSwitcher, isOn: binding(of: appSwitcher))
                    .tag(Page.appSwitcher)
                if let copyText {
                    switchRow(.copyText, isOn: binding(of: copyText))
                        .tag(Page.copyText)
                }
                if let clipboard {
                    switchRow(.clipboard, isOn: binding(of: clipboard))
                        .tag(Page.clipboard)
                }
            }
            Section("Gauge") {
                row(.about)
                    .explained(by: .about)
                    .tag(Page.about)
            }
        }
        .listStyle(.sidebar)
        .focused($isSidebarFocused)
        .onAppear { isSidebarFocused = true }
        // The list loses focus when the app is deactivated. Take it back on return, but
        // only if it had it: someone who tabbed to a control keeps their place.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            sidebarHadFocus = isSidebarFocused
        }
        .onChange(of: appearsActive) { _, isActive in
            if isActive && sidebarHadFocus { isSidebarFocused = true }
        }
    }

    /// The list's selection. ⌘-clicking the selected row asks to clear it; that is ignored,
    /// so the sidebar always shows which page is open.
    private var sidebarSelection: Binding<Page?> {
        Binding(
            get: { model.page },
            set: { page in
                if let page { model.show(page) }
            })
    }

    /// A row with a small switch after the page's name, for a module, Combined or a tool.
    private func switchRow(_ appearance: SettingsPageAppearance, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 4) {
            // Takes its full width: in a sidebar row next to a switch, the label is otherwise
            // offered too little room and truncates short names such as "Memory".
            Label {
                // Measured inside the row: macOS draws the sidebar larger or smaller as System
                // Settings says, and only the row has that font.
                appearance.title.measuringName(appearance.title) { nameWidths[appearance.symbolName] = $0 }
            } icon: {
                SidebarIcon(symbolName: appearance.symbolName, tint: appearance.tint)
            }
            .lineLimit(1)
            .fixedSize(horizontal: !SettingsSidebarWidth.cuts(name: longestName), vertical: false)
            .layoutPriority(1)
            Spacer(minLength: 0)
            BareSwitch(appearance.title, isOn: isOn)
                .controlSize(.mini)
                .fixedSize()
        }
        // A cut name is read in the help tag, which otherwise says what the page is for.
        .explained(by: appearance, help: SettingsSidebarWidth.cuts(name: longestName) ? appearance.title : nil)
    }

    private func binding(of tool: any SettingsTool) -> Binding<Bool> {
        Binding(get: { tool.isEnabled }, set: { tool.isEnabled = $0 })
    }

    private var combinedBinding: Binding<Bool> {
        Binding(get: { model.combined.isEnabled }, set: { model.combined.setEnabled($0) })
    }

    private func moduleBinding(_ id: FeatureID) -> Binding<Bool> {
        Binding(get: { model.isModuleEnabled(id) }, set: { model.setModuleEnabled($0, id) })
    }

    private func row(_ page: SettingsPageAppearance) -> some View {
        Label {
            page.title
        } icon: {
            SidebarIcon(symbolName: page.symbolName, tint: page.tint)
        }
    }
}

extension View {
    /// Says what `page` is for, when the pointer rests on its row and to VoiceOver: the pages
    /// themselves have no room for it. `help` stands in the help tag instead, where a row needs that.
    fileprivate func explained(by page: SettingsPageAppearance, help: Text? = nil) -> some View {
        self.help(help ?? page.description).accessibilityHint(page.description)
    }
}
