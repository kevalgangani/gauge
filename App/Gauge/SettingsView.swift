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
    private typealias Page = SettingsDestination.Page

    /// The content's size, below the toolbar, when the window opens: with the 52 pt unified
    /// toolbar the window is 900 × 640. The width is fixed, as in System Settings, but for
    /// a language whose page names need a wider sidebar, by which the window is wider then; the
    /// height is the smallest the window gets. It can be dragged taller, and grows by itself for a
    /// long dropdown (`SettingsWindowSizer`).
    private static let windowSize = CGSize(width: 900, height: 588)

    let model: SettingsModel
    let appSwitcher: any SettingsTool
    /// The open tab of the App Switcher's page.
    @State private var toolTabID: String?
    @State private var sizer = SettingsWindowSizer()
    @FocusState private var isSidebarFocused: Bool
    /// Whether the sidebar had keyboard focus when the app was last deactivated.
    @State private var sidebarHadFocus = true
    /// How wide each name that stands beside a switch is, in the font its row has.
    @State private var nameWidths: [String: CGFloat] = [:]
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        NavigationSplitView {
            sidebar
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
        .overlay(alignment: .topLeading) {
            SettingsWindowTracker(sizer: sizer, sidebarWidth: sidebarWidth)
                .frame(width: 0, height: 0)
        }
        .frame(width: Self.windowSize.width + sidebarWidth - SettingsSidebarWidth.standard)
        .frame(minHeight: Self.windowSize.height, idealHeight: Self.windowSize.height, maxHeight: .infinity)
        .environment(\.settingsWindowSizer, sizer)
    }

    private var longestName: CGFloat { nameWidths.values.max() ?? 0 }

    private var sidebarWidth: CGFloat { SettingsSidebarWidth.fitting(name: longestName) }

    private var sidebar: some View {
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
                switchRow(.appSwitcher, isOn: appSwitcherBinding)
                    .tag(Page.appSwitcher)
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
            get: { model.destination.page },
            set: { page in
                if let page { model.show(page) }
            })
    }

    /// A row with a small switch after the page's name, for a module, Combined or the App Switcher.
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

    private var appSwitcherBinding: Binding<Bool> {
        Binding(get: { appSwitcher.isEnabled }, set: { appSwitcher.isEnabled = $0 })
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

    /// The open page's tabs. The item is there on every page: macOS takes a toolbar without items away,
    /// and with it 20 pt of the window's height.
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        let bar = ToolbarItem(placement: .principal) {
            SettingsTabBar(tabs: tabs ?? Self.noTabs, isShown: tabs != nil)
        }
        if #available(macOS 26, *) {
            // It has its glass itself: once hidden, the item's doesn't come back.
            bar.sharedBackgroundVisibility(.hidden)
        } else {
            bar
        }
    }

    /// What the bar has while it can't be seen: the tabs most modules have.
    private static let noTabs = SettingsTabs(
        [SettingsTab.menuBar, .dropdown, .alerts].map { ($0, $0.title) }, selection: .constant(SettingsTab.menuBar))

    private var tabs: SettingsTabs? {
        if let module = openModule {
            return SettingsTabs(
                model.tabs(of: module).map { ($0, $0.title) },
                selection: Binding(
                    get: { model.openTab(of: module) }, set: { model.destination = .module(module.id, $0) }))
        }
        if model.destination == .appSwitcher, let tab = openToolTab, appSwitcher.tabs.count > 1 {
            return SettingsTabs(
                appSwitcher.tabs.map { ($0.id, $0.title) },
                selection: Binding(get: { tab.id }, set: { toolTabID = $0 }))
        }
        return nil
    }

    private var openModule: SettingsModel.Module? {
        guard case .module(let id, _) = model.destination else { return nil }
        return model.modules.first { $0.id == id }
    }

    private var openToolTab: SettingsToolTab? {
        appSwitcher.tabs.first { $0.id == toolTabID } ?? appSwitcher.tabs.first
    }

    @ViewBuilder private var detail: some View {
        switch model.destination {
        case .module:
            if let module = openModule {
                ModuleSettingsPane(model: model, module: module)
                    .navigationTitle(SettingsPageAppearance.module(module.feature).title)
                    // A fresh page per module, so one's scroll position and selection aren't reused.
                    .id(module.id)
            }
        case .combined:
            CombinedSettingsPane(model: model)
                .navigationTitle("Combined")
        case .appSwitcher:
            Form { openToolTab?.content }
                .formStyle(.grouped)
                .navigationTitle("App Switcher")
        case .about:
            AboutPane()
                .navigationTitle("About")
        case .general:
            GeneralSettingsPane(model: model)
                .navigationTitle("General")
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
