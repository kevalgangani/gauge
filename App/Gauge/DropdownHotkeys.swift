import GaugeCore
import GaugeUI
import HotkeyKit
import Observation

/// One global hotkey per module, opening and closing its dropdown from any app, and one for
/// the Combined dropdown. None is set out of the box; the user records them on a module's
/// page, on the Combined page or in General → Hotkeys.
///
/// Each is stored by `KeyboardShortcuts` under ``name(for:)``, "dropdown.<module id>", or
/// ``combinedName``, "dropdown.combined". Only the hotkeys that can open a dropdown now, the
/// module's or a related one's (and Combined's while it is shown), are registered with the system,
/// see ``activate(modules:combined:)``: the others would take their key from every app and do
/// nothing.
@MainActor
@Observable
final class DropdownHotkeys {
    /// The saved hotkeys, by module, for Settings to list.
    private(set) var hotkeys: [FeatureID: Hotkey] = [:]
    /// The Combined dropdown's saved hotkey.
    private(set) var combinedHotkey: Hotkey?
    /// The keys chosen for each feature shortcut, by its name.
    private(set) var shortcutHotkeys: [String: Hotkey] = [:]

    /// The modules that can have a hotkey, in feature order.
    @ObservationIgnored let featureIDs: [FeatureID]
    /// The features' own shortcuts, always active once registered.
    @ObservationIgnored let shortcuts: [FeatureShortcut]
    @ObservationIgnored private let center: HotkeyCenter
    /// Where the hotkeys are read and saved: the center, or a test's store.
    @ObservationIgnored private let store: any HotkeyStoring
    /// Registers the given actions with the system, replacing those set before: the center's,
    /// or a test's.
    @ObservationIgnored private let setActions: @MainActor ([String: @MainActor () -> Void]) -> Void
    /// What each module's hotkey and Combined's do, once ``register(toggle:toggleCombined:)``.
    @ObservationIgnored private var toggle: (@MainActor (FeatureID) -> Void)?
    @ObservationIgnored private var toggleCombined: @MainActor () -> Void = {}
    /// The modules whose hotkeys are registered, and whether Combined's is.
    @ObservationIgnored private var active: (modules: Set<FeatureID>, combined: Bool) = ([], false)

    init(
        featureIDs: [FeatureID], shortcuts: [FeatureShortcut] = [], center: HotkeyCenter = .shared,
        store: (any HotkeyStoring)? = nil,
        setActions: (@MainActor ([String: @MainActor () -> Void]) -> Void)? = nil
    ) {
        self.featureIDs = featureIDs
        self.shortcuts = shortcuts
        self.center = center
        self.store = store ?? center
        self.setActions = setActions ?? { center.setActions($0) }
        refresh()
    }

    /// The hotkey name of a module's dropdown.
    static func name(for featureID: FeatureID) -> String {
        dropdownPrefix + featureID.rawValue
    }

    /// What the names of the shortcuts that open a dropdown start with.
    static let dropdownPrefix = "dropdown."

    /// The hotkey name of the Combined dropdown.
    static let combinedName = dropdownPrefix + MenuBarInstanceID.combinedID

    /// Every hotkey name, the modules' then Combined's; a hotkey may be used by only one.
    var names: [String] { featureIDs.map(Self.name(for:)) + [Self.combinedName] + shortcuts.map(\.id) }

    /// The module whose hotkey name is `name`, if any.
    func featureID(forName name: String) -> FeatureID? {
        featureIDs.first { Self.name(for: $0) == name }
    }

    /// Makes each active module's hotkey call `toggle` with the module, and the Combined hotkey
    /// call `toggleCombined`, from any app. Which are active is set by
    /// ``activate(modules:combined:)``; none until then.
    func register(
        toggle: @escaping @MainActor (FeatureID) -> Void, toggleCombined: @escaping @MainActor () -> Void = {}
    ) {
        self.toggle = toggle
        self.toggleCombined = toggleCombined
        apply()
    }

    /// Lets `features` ask for the keys of their own shortcuts, as recorded at that moment.
    func answerShortcutTexts(of features: [any Feature]) {
        for feature in features {
            feature.setShortcutTexts { [weak self] in self?.shortcutHotkeys[$0]?.displayText }
        }
    }

    /// Registers only the hotkeys of `modules` (those that can open a dropdown), and
    /// Combined's when `combined` (shown), unregistering the others.
    func activate(modules: Set<FeatureID>, combined: Bool) {
        guard modules != active.modules || combined != active.combined else { return }
        active = (modules, combined)
        apply()
    }

    private func apply() {
        guard let toggle else { return }
        var actions: [String: @MainActor () -> Void] = [:]
        for id in featureIDs where active.modules.contains(id) {
            actions[Self.name(for: id)] = { toggle(id) }
        }
        if active.combined { actions[Self.combinedName] = toggleCombined }
        for shortcut in shortcuts { actions[shortcut.id] = shortcut.action }
        setActions(actions)
    }

    /// The Edit Hotkey sheet's draft for `featureID`. When the sheet ends, the list is
    /// refreshed; the package registers a saved hotkey itself.
    func editModel(for featureID: FeatureID) -> HotkeyEditModel {
        editModel(name: Self.name(for: featureID))
    }

    /// The Edit Hotkey sheet's draft for the Combined dropdown.
    func combinedEditModel() -> HotkeyEditModel {
        editModel(name: Self.combinedName)
    }

    func editModel(forShortcut shortcut: FeatureShortcut) -> HotkeyEditModel {
        editModel(name: shortcut.id)
    }

    /// The shortcut `name` for a row that saves it as soon as it is recorded; `refusalText` says
    /// that another name uses a shortcut.
    func editModel(
        name: String, refusalText: @escaping @MainActor (_ hotkey: Hotkey, _ owner: String) -> String
    ) -> HotkeyEditModel {
        HotkeyEditModel(
            name: name, otherNames: names, store: store, onFinish: { [weak self] in self?.refresh() },
            refusalText: refusalText)
    }

    private func editModel(name: String) -> HotkeyEditModel {
        HotkeyEditModel(name: name, otherNames: names, store: store) { [weak self] in
            self?.refresh()
        }
    }

    private func refresh() {
        hotkeys = Dictionary(
            uniqueKeysWithValues: featureIDs.compactMap { id in
                store.hotkey(named: Self.name(for: id)).map { (id, $0) }
            })
        combinedHotkey = store.hotkey(named: Self.combinedName)
        shortcutHotkeys = Dictionary(
            uniqueKeysWithValues: shortcuts.compactMap { shortcut in
                store.hotkey(named: shortcut.id).map { (shortcut.id, $0) }
            })
    }
}
