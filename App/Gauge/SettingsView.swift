import GaugeCore
import GaugeUI
import SwiftUI

/// The Settings window, laid out like System Settings and drawn by macOS: a
/// `NavigationSplitView` whose sidebar lists General, one row per module and one for the
/// Combined item (each with its on/off switch), and About, and the selected page as a grouped `Form`.
///
/// The window, the sidebar, its selection and the toolbar are the system's own on every
/// supported macOS; this view draws none of them. The sidebar list takes keyboard focus
/// when the window opens, and gets it back when the app is reactivated if it had it
/// before. A page is always selected.
struct SettingsView: View {
    /// The content's size, below the toolbar, when the window opens: with the 52 pt unified
    /// toolbar the window is 900 × 672, which has room for the whole sidebar. The width is fixed, as in
    /// System Settings, but for a language whose page names need a wider sidebar, by which the window
    /// is wider then; the height is the smallest the window gets. It can be dragged taller, and grows by
    /// itself for a long dropdown (`SettingsWindowSizer`).
    private static let windowSize = CGSize(width: 900, height: 620)

    let model: SettingsModel
    let appSwitcher: any SettingsTool
    var copyText: (any SettingsTool)?
    /// The open tab of the App Switcher's page.
    @State private var toolTabID: String?
    @State private var sizer = SettingsWindowSizer()
    @State private var content = SettingsWindowContent()
    /// How wide each name that stands beside a switch is, in the font its row has.
    @State private var nameWidths: [String: CGFloat] = [:]

    var body: some View {
        ZStack {
            if content.isHeld { pages }
        }
        .overlay(alignment: .topLeading) {
            SettingsWindowTracker(sizer: sizer, content: content, sidebarWidth: sidebarWidth)
                .frame(width: 0, height: 0)
        }
        .frame(width: Self.windowSize.width + sidebarWidth - SettingsSidebarWidth.standard)
        // A window without its views keeps its size.
        .frame(minHeight: Self.windowSize.height, idealHeight: Self.windowSize.height, maxHeight: .infinity)
        .environment(\.settingsWindowSizer, sizer)
    }

    private var pages: some View {
        NavigationSplitView {
            SettingsSidebar(
                model: model, appSwitcher: appSwitcher, copyText: copyText, nameWidths: $nameWidths
            )
            // The column width alone leaves the sidebar narrower on recent macOS, which
            // clips the module switches; the frame holds it at the intended width.
            .frame(minWidth: sidebarWidth)
            .navigationSplitViewColumnWidth(min: sidebarWidth, ideal: sidebarWidth, max: sidebarWidth)
            // System Settings has no sidebar toggle; neither does this window.
            .toolbar(removing: .sidebarToggle)
        } detail: {
            // The toolbar belongs to the stack and not to the page, with which the tab bar would be made
            // anew at every change; see `SettingsTabBar`.
            ZStack { detail }
                .toolbar { toolbar }
                // A line always divides the toolbar from the page. macOS draws one only
                // once the page scrolls under the toolbar; this one sits in the same place.
                // Below it the grouped form keeps 20 pt above the first card, the same as
                // its side margins.
                .overlay(alignment: .top) { Divider() }
        }
    }

    private var sidebarWidth: CGFloat { SettingsSidebarWidth.fitting(name: nameWidths.values.max() ?? 0) }

    /// The open page's tabs. The item is there on every page: macOS takes a toolbar without items away,
    /// and with it 20 pt of the window's height.
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        let bar = ToolbarItem(placement: .principal) {
            OpenPageTabs(model: model, appSwitcher: appSwitcher, toolTabID: $toolTabID)
        }
        if #available(macOS 26, *) {
            // It has its glass itself: once hidden, the item's doesn't come back.
            bar.sharedBackgroundVisibility(.hidden)
        } else {
            bar
        }
    }

    @ViewBuilder private var detail: some View {
        // Not what depends on the open tab: a change of tab would draw the whole window again.
        switch model.page {
        case .module(let id):
            if let module = model.modules.first(where: { $0.id == id }) {
                ModuleSettingsPane(model: model, module: module)
                    .navigationTitle(SettingsPageAppearance.module(module.feature).title)
            }
        case .combined:
            CombinedSettingsPane(model: model)
                .navigationTitle("Combined")
        case .appSwitcher:
            Form { appSwitcher.tab(toolTabID)?.content }
                .formStyle(.grouped)
                .navigationTitle("App Switcher")
        case .copyText:
            Form {
                if let copyText {
                    Section {
                        ForEach(copyText.shortcuts) { shortcut in
                            ModuleShortcutRow(
                                model: model, title: "Shortcut", detail: "Works in any app.", name: shortcut.id)
                        }
                    }
                    .disabled(!copyText.isEnabled)
                    copyText.tab(nil)?.content
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Copy Text")
        case .about:
            AboutPane()
                .navigationTitle("About")
        case .general:
            GeneralSettingsPane(model: model)
                .navigationTitle("General")
        }
    }
}

/// The tabs of the open page in the toolbar, if it has any.
private struct OpenPageTabs: View {
    let model: SettingsModel
    let appSwitcher: any SettingsTool
    @Binding var toolTabID: String?

    var body: some View {
        let tabs = tabs
        SettingsTabBar(tabs: tabs ?? Self.noTabs, isShown: tabs != nil)
    }

    /// What the bar has while it can't be seen: the tabs most modules have.
    private static let noTabs = SettingsTabs(
        titles: [SettingsTab.menuBar, .dropdown, .alerts].map(\.title), selection: .constant(0))

    private var tabs: SettingsTabs? {
        if case .module(let id, _) = model.destination, let module = model.modules.first(where: { $0.id == id }) {
            let tabs = model.tabs(of: module)
            return SettingsTabs(
                titles: tabs.map(\.title),
                selection: Binding(
                    get: { tabs.firstIndex(of: model.openTab(of: module)) ?? 0 },
                    set: { model.destination = .module(id, tabs[$0]) }))
        }
        let tabs = appSwitcher.tabs
        if model.destination == .appSwitcher, tabs.count > 1 {
            return SettingsTabs(
                titles: tabs.map(\.title),
                selection: Binding(
                    get: { tabs.firstIndex { $0.id == toolTabID } ?? 0 }, set: { toolTabID = tabs[$0].id }))
        }
        return nil
    }
}

extension SettingsTool {
    /// The tab `id`, or the first.
    fileprivate func tab(_ id: String?) -> SettingsToolTab? { tabs.first { $0.id == id } ?? tabs.first }
}
