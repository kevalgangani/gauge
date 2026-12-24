import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

/// Keeps the Mac awake for a while or until turned off.
///
/// Unlike the other modules it samples nothing: it acts, and only while it is on does it follow
/// the clock and the power source. It stays on while monitoring is paused, and ends with its
/// menu bar item, its module or Gauge. It is never on at launch.
public final class KeepAwakeMonitor: Feature {
    /// Stable identifier, `"keepAwake"`.
    public static let id: FeatureID = "keepAwake"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("Keep Awake", bundle: .keepAwakeFeature)
    /// SF Symbol shown in Settings, and in the menu bar while the Mac is kept awake.
    public static let symbolName = "cup.and.saucer.fill"
    /// Colour of its tile in Settings.
    public static let tint = Color.brown
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource(
        "Keeps the Mac awake for a while, or until you turn it off.", bundle: .keepAwakeFeature)

    /// The menu bar symbol while it's off.
    static let offSymbolName = "cup.and.saucer"
    /// The Keep Awake item's id.
    static let itemID = "keepAwake"
    /// The Toggle Keep Awake shortcut's saved name.
    static let toggleShortcutID = "keepAwake.toggle"

    let model: KeepAwakeModel
    let preferences: KeepAwakePreferences
    private let notificationCenter: NotificationCenter
    private var quitObserver: (any NSObjectProtocol)?
    private var openDetails = DetailOpenCount()

    /// Creates the feature on this Mac. It keeps nothing awake until asked to.
    public convenience init() {
        self.init(
            preferences: KeepAwakePreferences(), sleep: SystemSleepPreventer(), power: SystemKeepAwakePower(),
            clock: SystemKeepAwakeClock())
    }

    init(
        preferences: KeepAwakePreferences, sleep: any SleepPreventing, power: any KeepAwakePower,
        clock: any KeepAwakeClock, notificationCenter: NotificationCenter = .default
    ) {
        self.preferences = preferences
        self.notificationCenter = notificationCenter
        model = KeepAwakeModel(preferences: preferences, sleep: sleep, power: power, clock: clock)
        // No queue: the notification comes on the main thread, and the app is gone right after it.
        quitObserver = notificationCenter.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil
        ) { [weak self] _ in MainActor.assumeIsolated { self?.model.stop() } }
    }

    isolated deinit {
        if let quitObserver { notificationCenter.removeObserver(quitObserver) }
    }

    /// Every Mac can be kept awake.
    public var isAvailable: Bool { true }

    /// It isn't monitoring, so pausing that neither ends it nor keeps it from starting.
    public var startsWhilePaused: Bool { true }

    /// The Keep Awake item, off until added.
    public var menuBarItems: [MenuBarItem] {
        let item = MenuBarItem(
            id: Self.itemID, title: Self.displayName, caption: Self.displayName,
            summary: LocalizedStringResource("Shows when the Mac is kept awake.", bundle: .keepAwakeFeature),
            symbolName: Self.symbolName, tint: .brown, defaultEnabled: false, supportedStyles: [.value],
            reading: { [model] in Self.menuBarReading(model) })
        return [item]
    }

    /// A cup, filled while the Mac is kept awake, with the time left when there is one.
    static func menuBarReading(_ model: KeepAwakeModel) -> MenuBarReading {
        MenuBarReading(
            valueText: KeepAwakeText.value(model), fraction: nil, warningValue: nil,
            symbolName: model.isOn ? symbolName : offSymbolName,
            valueLayout: model.timeLeft == nil ? .symbolOnly : .symbolAndText,
            spokenValue: model.timeLeft.map { KeepAwakeText.spokenTime($0) },
            reservedValueTexts: [KeepAwakeText.time(.zero)])
    }

    public var detailView: AnyView {
        AnyView(KeepAwakeDetailView(model: model, preferences: preferences))
    }

    /// Nil: the options are in ``settingsSections(in:)``.
    public var settingsView: AnyView? { nil }

    /// What happens while it's on, on the Options tab. The app adds both shortcuts below.
    public func settingsSections(in tab: SettingsTab) -> AnyView? {
        tab == .options ? AnyView(KeepAwakeSettingsView(preferences: preferences, model: model)) : nil
    }

    /// Toggle Keep Awake: on until turned off, or off. It does nothing without the menu bar
    /// item, which is what shows that the Mac is kept awake.
    public var shortcuts: [FeatureShortcut] {
        let toggle = FeatureShortcut(
            id: Self.toggleShortcutID,
            title: LocalizedStringResource("Turn Keep Awake on or off", bundle: .keepAwakeFeature)
        ) { [weak self] in self?.model.toggle() }
        return [toggle]
    }

    /// Lets it be turned on; the shared timer isn't used.
    public func start(sampler: Sampler) {
        model.start()
    }

    /// Turns it off: its last item or its module was turned off.
    public func stop() {
        model.stop()
    }

    public func detailDidOpen() {
        openDetails.open()
        model.refreshHasBattery()
        model.isShown = true
    }

    public func detailDidClose() {
        guard openDetails.close() else { return }
        model.isShown = false
        model.clearNotice()
    }
}
