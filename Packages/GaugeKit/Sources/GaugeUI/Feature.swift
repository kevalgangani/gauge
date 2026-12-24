import GaugeCore
import SwiftUI

/// A self-contained monitoring feature (CPU, memory, ...) hosted by the app.
///
/// Uses `AnyView` rather than associated types so the app can hold `[any Feature]`.
@MainActor
public protocol Feature: AnyObject, HistorySource {
    /// Stable identifier used for settings and ordering.
    static var id: FeatureID { get }
    /// User-visible name of the feature.
    static var displayName: LocalizedStringResource { get }
    /// SF Symbol name representing the feature, shown beside its name in Settings.
    static var symbolName: String { get }
    /// Colour of the feature's tile in Settings. Never used in the menu bar.
    static var tint: Color { get }
    /// One sentence saying what the feature is for: the help tag of its row in Settings, and what
    /// VoiceOver adds there.
    static var summary: LocalizedStringResource { get }
    /// Whether the module is on until the user says otherwise. Defaults to `true`.
    static var isOnByDefault: Bool { get }
    /// Whether the feature can run on this machine.
    var isAvailable: Bool { get }
    /// Items this feature contributes to the menu bar.
    var menuBarItems: [MenuBarItem] { get }
    /// The popover detail view.
    var detailView: AnyView { get }
    /// All the feature's settings as bare rows, shown once on the Options tab. Only for a feature
    /// that doesn't sort them into tabs yet: return nil once they are in ``settingsSections(in:)``
    /// and ``settingsRows(in:)``, or they show twice.
    var settingsView: AnyView? { get }
    /// The module's own command, such as "Open Activity Monitor": the button at the left of the
    /// dropdown's title bar, and a line of the items' right-click menu. Only the first is shown.
    ///
    /// The app adds "Gauge Settings" to both itself, so don't include one.
    var menuItems: [DropdownMenuItem] { get }
    /// Keyboard shortcuts for the feature's own actions, listed under Shortcuts on the Options tab
    /// and under Hotkeys in General.
    var shortcuts: [FeatureShortcut] { get }
    /// Gives the feature a way to ask for the keys of one of its ``shortcuts`` as text, such as "⌃⌥M", for
    /// saying which to press. It answers with what is recorded at that moment, nil without keys. The app
    /// calls it once, when it has made the features. The default ignores it.
    func setShortcutTexts(_ text: @escaping @MainActor (_ shortcutID: String) -> String?)
    /// The charts of this feature's history window, top to bottom; empty for no history window.
    var historyCharts: [HistoryChartSpec] { get }
    /// The dropdown the menu bar item `itemID` opens. Defaults to ``detailView``; override it
    /// when the feature's items open different dropdowns.
    func detailView(for itemID: String) -> AnyView
    /// The command of `itemID`'s dropdown and menu. Defaults to ``menuItems``.
    func menuItems(for itemID: String) -> [DropdownMenuItem]
    /// The history charts shown on hover over the graph of `itemID`'s dropdown. Defaults to
    /// ``historyCharts``.
    func historyCharts(for itemID: String) -> [HistoryChartSpec]
    /// Not used by the app any more.
    func settingsView(for itemID: String) -> AnyView?
    /// Asks the feature to call `onChange` whenever ``menuBarItems`` changes on its own,
    /// such as when a device connects. The app reloads the menu bar and Settings then.
    func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void)
    /// Sections shown on the Menu Bar tab. Only for a feature that doesn't use
    /// ``settingsSections(in:)`` yet.
    func settingsSections(for itemID: String) -> AnyView?
    /// The feature's own groups in `tab` of its Settings page, or nil for none. Return whole
    /// `Section`s, without a `Form`.
    ///
    /// The app builds what every feature has: items, styles and looks (Menu Bar), sections, colours,
    /// app shortcuts, shortcut and preview (Dropdown), limits (Alerts) and the shortcuts of
    /// ``shortcuts`` (Options). The feature's groups come after those, on the Dropdown and Options
    /// tabs before them. A tab with nothing on it isn't shown; which have something is asked when the modules
    /// are listed, so whether there are rows must not depend on a reading.
    func settingsSections(in tab: SettingsTab) -> AnyView?
    /// The feature's own rows in a `group` the app builds, or nil for none. Return bare rows:
    /// `Toggle`s, ``SettingsPicker``s (not bare `Picker`s) and `LabeledContent`s. Each top-level
    /// view, including each view a `ForEach` expands into, becomes one row, so don't wrap them in a
    /// `Section` or stack.
    func settingsRows(in group: SettingsRowGroup) -> AnyView?
    /// What the Menu Bar tab shows when none of the feature's items is set up there
    /// (``MenuBarItem/hasSettingsPage``). Only for a feature that doesn't use
    /// ``settingsSections(in:)`` yet.
    var settingsPage: FeatureSettingsPage? { get }
    /// The feature's dropdown layout, colours and apps row, shared by its dropdowns and the
    /// Dropdown tab of its Settings page; nil when the dropdown can't be changed.
    var dropdownCustomization: DropdownCustomization? { get }
    /// The feature's block in the Combined dropdown, under the module's name. Defaults to
    /// ``detailView`` drawn as a summary (`\.isDropdownSummary`): its overview, or the first shown
    /// section of one without, and no header.
    var combinedSummary: AnyView { get }
    /// What the feature's block in the Combined dropdown adds once it is opened, or nil for nothing.
    /// Defaults to the sections marked ``DropdownSection/isInCombined`` that have something in them
    /// (``DropdownCustomization/presentSections``) and that the user hasn't hidden.
    var combinedDetail: AnyView? { get }
    /// Whether ``combinedSummary`` draws the feature's name (`\.overviewTitle`), as an
    /// ``OverviewSection`` does. Else the Combined dropdown puts it above. Defaults to whether the
    /// dropdown has an overview; a feature whose overview is no ``OverviewSection`` says `false`.
    var hasNameInSummary: Bool { get }
    /// Other modules the feature's dropdown shows one line of, each as a section.
    var relatedModules: [RelatedModule] { get }
    /// The value other modules' dropdowns show for this feature, for example "17%"; nil for none.
    /// Read while rendering, like a menu bar item's reading.
    var relatedValue: String? { get }
    /// Begins sampling by subscribing to the shared sampler.
    func start(sampler: Sampler)
    /// Stops sampling and releases subscriptions.
    func stop()
    /// Called when monitoring is paused (`true`) or resumed (`false`) while the feature runs.
    /// Paused, the feature does nothing in the background beyond the shared sampler (which
    /// the app stops): no timers, no lookups, no watchers. Resumed, it picks them up again
    /// without forgetting what it knew. The app never starts a feature while paused, unless
    /// it ``startsWhilePaused``.
    func setPaused(_ paused: Bool)
    /// Called with `true` before the feature is started only to be looked at: for the preview on its
    /// page in Settings, with nothing of it in the menu bar. Looking changes nothing. So a feature that
    /// acts, like one that applies saved volumes, only reads then: no device, no app and no saved
    /// setting changes until somebody changes it. Called with `false` when it is needed for real, also
    /// while it runs, and after it was stopped. The default does nothing, right for a feature that only
    /// reads anyway.
    func setReadOnly(_ isReadOnly: Bool)
    /// Whether the feature is started even while monitoring is paused, as one that acts rather
    /// than monitors is. Defaults to `false`: it waits for resume.
    var startsWhilePaused: Bool { get }
    /// Drops the previous sample that rates and deltas are measured from, so the first
    /// sample after a pause starts afresh instead of averaging over the pause. Values shown
    /// are kept.
    func resetBaseline()
    /// Called when the detail view becomes visible.
    func detailDidOpen()
    /// Called when the detail view is dismissed.
    func detailDidClose()
    /// Called instead of ``detailDidOpen()`` for the picture of the dropdown in Settings, which is
    /// looked at for as long as the window stays open. A feature with a list of processes, which costs
    /// much to read, reads it once for it, and again when an option of the list changes; everything
    /// else stays live. Defaults to ``detailDidOpen()``.
    func previewDidOpen()
    /// Called when the picture is gone. Defaults to ``detailDidClose()``.
    func previewDidClose()
    /// Called instead of ``detailDidOpen()`` when only ``combinedSummary`` becomes visible, in the
    /// Combined dropdown. ``detailDidOpen()`` follows once the feature's block is opened there, and
    /// ``detailDidClose()`` when it is closed again, while the summary stays.
    ///
    /// A feature that reads something only for the sections below its overview, above all processes,
    /// does here what the overview needs. Defaults to ``detailDidOpen()``.
    func summaryDidOpen()
    /// Called when the summary is gone again. Defaults to ``detailDidClose()``.
    func summaryDidClose()
}

extension Feature {
    /// The conforming type's `id`, reachable from an `any Feature` value.
    public var featureID: FeatureID { Self.id }

    /// Grey, like a page without a colour of its own.
    public static var tint: Color { .gray }

    /// No description.
    public static var summary: LocalizedStringResource { .blank }

    /// A module is on until switched off.
    public static var isOnByDefault: Bool { true }

    /// No command of its own.
    public var menuItems: [DropdownMenuItem] { [] }

    /// No shortcuts of its own.
    public var shortcuts: [FeatureShortcut] { [] }

    /// Reads as for the dropdown.
    public func previewDidOpen() { detailDidOpen() }

    /// Ends what ``previewDidOpen()`` began.
    public func previewDidClose() { detailDidClose() }

    /// Reads for the whole dropdown.
    public func summaryDidOpen() { detailDidOpen() }

    /// Ends what ``summaryDidOpen()`` began.
    public func summaryDidClose() { detailDidClose() }

    /// No history window until the feature describes its charts.
    public var historyCharts: [HistoryChartSpec] { [] }

    /// Every item opens the feature's one dropdown.
    public func detailView(for itemID: String) -> AnyView { detailView }

    /// Every item's dropdown has the feature's command.
    public func menuItems(for itemID: String) -> [DropdownMenuItem] { menuItems }

    /// Every item's dropdown shows all of the feature's history charts.
    public func historyCharts(for itemID: String) -> [HistoryChartSpec] { historyCharts }

    /// The feature's rows.
    public func settingsView(for itemID: String) -> AnyView? { settingsView }

    /// Nothing runs in the background beyond the shared sampler.
    public func setPaused(_ paused: Bool) {}

    /// The feature names none of its shortcuts.
    public func setShortcutTexts(_ text: @escaping @MainActor (_ shortcutID: String) -> String?) {}

    /// The default reads only, looked at or not.
    public func setReadOnly(_ isReadOnly: Bool) {}

    /// A feature turned on while monitoring is paused waits for resume.
    public var startsWhilePaused: Bool { false }

    /// No baseline to drop.
    public func resetBaseline() {}

    /// The items never change on their own.
    public func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) {}

    /// No sections.
    public func settingsSections(for itemID: String) -> AnyView? { nil }

    /// No groups of the feature's own in any tab.
    public func settingsSections(in tab: SettingsTab) -> AnyView? { nil }

    /// No rows of the feature's own in the app's groups.
    public func settingsRows(in group: SettingsRowGroup) -> AnyView? { nil }

    /// No page of the feature's own.
    public var settingsPage: FeatureSettingsPage? { nil }

    /// The detail view's overview or first shown section; see ``DropdownSummary``.
    public var combinedSummary: AnyView {
        AnyView(
            detailView.environment(\.isDropdownSummary, true).environment(\.keepsHeaderInSummary, !hasNameInSummary))
    }

    /// The sections marked ``DropdownSection/isInCombined`` that the user hasn't hidden, in short, or nil
    /// when there is nothing in any of them.
    public var combinedDetail: AnyView? {
        guard let customization = dropdownCustomization else { return nil }
        let present = customization.presentSections
        guard
            customization.sections.contains(where: {
                $0.isInCombined && customization.isShown($0.id) && present.contains($0.id)
            })
        else { return nil }
        return AnyView(detailView.environment(\.isDropdownSummary, true).environment(\.isSummaryDetail, true))
    }

    /// Whether the dropdown has an overview.
    public var hasNameInSummary: Bool {
        dropdownCustomization?.sections.contains { $0.id == DropdownSection.overview.id } ?? false
    }

    /// The dropdown shows no other module.
    public var relatedModules: [RelatedModule] { [] }

    /// Nothing for other modules to show.
    public var relatedValue: String? { nil }

    /// The dropdown can't be changed.
    public var dropdownCustomization: DropdownCustomization? { nil }

    /// The sections of the dropdown the user can arrange, in their default order.
    public var dropdownSections: [DropdownSection] { dropdownCustomization?.sections ?? [] }

    /// The colours of the dropdown the user can change.
    public var dropdownColors: [DropdownColorWell] { dropdownCustomization?.colorWells ?? [] }

    /// History is keyed by the feature's own id.
    public var historySourceID: FeatureID { Self.id }

    /// Features report nothing to history until they opt in.
    public func historyValues() -> [HistoryValue] { [] }
}
