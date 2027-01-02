import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The output device in use, its volume and mute, and switching between outputs.
///
/// Unlike the other modules it doesn't sample on the shared timer: Core Audio reports every
/// change, so the model follows those while the module is started.
public final class SoundMonitor: Feature {
    /// Stable identifier, `"sound"`.
    public static let id: FeatureID = "sound"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("Sound", bundle: .soundFeature)
    /// SF Symbol shown in Settings.
    public static let symbolName = "speaker.wave.2.fill"
    /// Colour of its tile in Settings.
    public static let tint = Color.pink
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource(
        "Output devices, microphones and the volume of each app.", bundle: .soundFeature)

    /// The Volume item's id.
    static let volumeItemID = "sound.volume"
    /// Bundle identifier of Audio MIDI Setup, in the dropdown's apps row by default.
    static let audioMIDISetupBundleID = "com.apple.audio.AudioMIDISetup"

    let model: SoundModel
    let microphone: MicrophoneModel
    let appAudio: AppAudioModel
    let preferences: SoundPreferences
    /// Device priority for outputs and for microphones.
    let outputPriority: DevicePriorityModel
    let inputPriority: DevicePriorityModel
    /// Shows a notice of Mic Mute on the screen; tests keep it off.
    var showNotice: @MainActor (MicMuteNotice) -> Void
    /// The keys of a shortcut as text, from the app.
    private var shortcutText: @MainActor (String) -> String? = { _ in nil }
    /// Whether somebody could see or end Mic Mute when that was last asked.
    private var canEndMicMute = false
    /// Hears of settings that change while Gauge runs.
    private var settingsObservation: NotificationObservation?
    private let volumeKeys = VolumeKeySteps()
    private var openDetails = DetailOpenCount()
    private var isRunning = false
    /// The dropdown's sections and apps row, changed on the Dropdown tab of Settings.
    public let dropdownCustomization: DropdownCustomization?

    /// Creates the feature on the real audio system.
    public convenience init() {
        self.init(hardware: SystemSoundHardware(), appSystem: SystemAppAudio(), preferences: SoundPreferences())
        appAudio.startIfNeeded()
        if Self.isGauge(Bundle.main.bundleURL, environment: ProcessInfo.processInfo.environment) {
            keepHoldingMicMute(settings: SettingsStore(), defaults: .standard)
        }
        updateVolumeKeys(prompting: false)
    }

    /// Whether this process is Gauge itself. The app's tests run in a copy of it, with the user's settings, and
    /// the package's tests make the real modules too: neither may touch this Mac's microphones.
    static func isGauge(_ bundle: URL, environment: [String: String]) -> Bool {
        bundle.pathExtension == "app" && environment["XCTestConfigurationFilePath"] == nil
    }

    /// Mic Mute holds from launch, unless nobody could see or end it: with the module off and no shortcut.
    /// Called again it acts only when that has changed. macOS says that a setting changed while it is being
    /// saved, so this also runs in the middle of Mic Mute's own work.
    func holdMicMute(settings: SettingsStore, defaults: UserDefaults) {
        // KeyboardShortcuts saves a shortcut as text, and false for one that was taken away.
        let shortcut = defaults.string(forKey: "KeyboardShortcuts_\(Self.micMuteShortcutID)")
        let couldEndMicMute = canEndMicMute
        canEndMicMute = settings.isModuleEnabled(featureID) || shortcut?.contains("{") == true
        guard canEndMicMute, !couldEndMicMute else { return }
        guard microphone.holdFromLaunch() else { return }
        // Who forgot it must learn why nobody hears them. By then Gauge is up and knows its shortcuts.
        microphone.after(1) { [weak self] in
            guard let self, microphone.isMicMuted else { return }
            sayMicMute(isOn: true, isReminder: true)
        }
    }

    /// The same whenever the module is turned on or the shortcut is set while Gauge runs.
    func keepHoldingMicMute(settings: SettingsStore, defaults: UserDefaults) {
        holdMicMute(settings: settings, defaults: defaults)
        let name = UserDefaults.didChangeNotification
        settingsObservation = NotificationObservation(name, center: .default) { [weak self] in
            self?.holdMicMute(settings: settings, defaults: defaults)
        }
    }

    init(
        hardware: any SoundHardware, appSystem: any AppAudioSystem = NoAppAudio(), preferences: SoundPreferences,
        settings: SettingsStore = SettingsStore(), defaults: UserDefaults = .standard
    ) {
        self.model = SoundModel(hardware: hardware)
        self.microphone = MicrophoneModel(hardware: hardware, defaults: defaults)
        self.appAudio = AppAudioModel(system: appSystem, defaults: defaults) { [weak hardware] in
            guard let hardware else { return AppAudioOutputs() }
            let outputs = hardware.devices(.output)
            let defaultID = hardware.defaultDevice(.output)
            return AppAudioOutputs(
                connected: Set(outputs.map(\.uid)), defaultUID: outputs.first { $0.id == defaultID }?.uid,
                defaultID: defaultID,
                transports: Dictionary(outputs.map { ($0.id, $0.transport) }, uniquingKeysWith: { first, _ in first }))
        }
        self.preferences = preferences
        let hud = SoundHUD()
        showNotice = { hud.show($0) }
        self.dropdownCustomization = SoundDropdown.customization(settings: settings)
        outputPriority = DevicePriorityModel(scope: .output, defaults: defaults) { [weak hardware] uid in
            try Self.select(uid, scope: .output, on: hardware)
        }
        inputPriority = DevicePriorityModel(scope: .input, defaults: defaults) { [weak hardware] uid in
            try Self.select(uid, scope: .input, on: hardware)
        }
        model.onHeadphonesDisconnected = { [weak self] in self?.headphonesDisconnected() }
        model.onDevicesRead = { [weak self] devices, current in
            guard let self else { return }
            outputPriority.devicesRead(devices, currentUID: current, onlyToLook: model.isReadOnly)
        }
        model.onOutputPicked = { [weak self] in self?.outputPriority.pickedByHand() }
        microphone.onDevicesRead = { [weak self] devices, current in
            guard let self else { return }
            // Mic Mute's shortcut reads them too, while nothing of Sound runs, and switches none.
            inputPriority.devicesRead(
                devices, currentUID: current, onlyToLook: microphone.isReadOnly || !isRunning)
        }
        microphone.onInputPicked = { [weak self] in self?.inputPriority.pickedByHand() }
        preferences.onFinerVolumeStepsChanged = { [weak self] in self?.updateVolumeKeys(prompting: true) }
        microphone.priorityDecides = { [weak self] in self?.inputPriority.isEnabled ?? false }
        microphone.onMicMuteChanged = { [weak self] in self?.sayMicMute(isOn: $0) }
    }

    /// Says on the screen that Mic Mute is on or off.
    private func sayMicMute(isOn: Bool, isReminder: Bool = false) {
        let state: MicMuteNotice.State = isOn ? microphone.areAllSilent ? .muted : .on : .off
        let shortcut = isOn ? shortcutText(Self.micMuteShortcutID) : nil
        let isFromSwitch = microphone.isSwitching
        showNotice(
            MicMuteNotice(
                state: state, shortcut: shortcut, isReminder: isReminder, isFromSwitch: isFromSwitch,
                warning: isFromSwitch ? microphone.warning : nil))
    }

    /// Every Mac has an audio system.
    public var isAvailable: Bool { true }

    /// The Volume item, off until added.
    public var menuBarItems: [MenuBarItem] {
        let volume = MenuBarItem(
            id: Self.volumeItemID, title: LocalizedStringResource("Volume", bundle: .soundFeature),
            caption: Self.displayName,
            summary: LocalizedStringResource("The volume of the output in use.", bundle: .soundFeature),
            symbolName: Self.symbolName, tint: .pink, defaultEnabled: false,
            supportedStyles: [.value, .labelValue, .bar, .ring],
            reading: { [model] in Self.menuBarReading(model) })
        let mic = MenuBarItem(
            id: Self.micItemID, title: LocalizedStringResource("Microphone", bundle: .soundFeature),
            caption: LocalizedStringResource("Mic", bundle: .soundFeature),
            summary: LocalizedStringResource("Shows whether Mic Mute is on.", bundle: .soundFeature),
            symbolName: "mic.fill", tint: .orange, defaultEnabled: false, supportedStyles: [.value],
            styleNames: [.value: LocalizedStringResource("Symbol", bundle: .soundFeature)],
            reading: { [microphone] in Self.micReading(microphone) })
        return [volume, mic]
    }

    /// The Microphone item's id.
    static let micItemID = "sound.mic"

    /// A microphone, crossed out while Mic Mute is on; the symbol alone. It is read as "Muted" only while
    /// every microphone is silent. With one that may be open it has a small triangle.
    static func micReading(_ microphone: MicrophoneModel) -> MenuBarReading {
        guard microphone.isMicMuted else {
            return MenuBarReading(
                valueText: String(localized: "On", bundle: .module), fraction: nil, warningValue: nil,
                symbolName: "mic.fill", valueLayout: .symbolOnly)
        }
        let isWarned = microphone.warning != nil
        let warning = MenuBarSymbolOverlay(
            symbolName: "exclamationmark.triangle.fill", region: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5),
            heightFraction: 1)
        return MenuBarReading(
            valueText: microphone.isEverythingSilent
                ? String(localized: "Muted", bundle: .module) : String(localized: "Mic Mute On", bundle: .module),
            fraction: nil, warningValue: nil, symbolName: "mic.slash.fill", symbolOverlay: isWarned ? warning : nil,
            spokenStatus: isWarned ? String(localized: "a microphone may still be open", bundle: .module) : nil,
            valueLayout: .symbolOnly)
    }

    /// The volume as a percent, with a speaker that shows it and mute.
    static func menuBarReading(_ model: SoundModel) -> MenuBarReading {
        let volume = model.volume
        let shown = model.isMuted ? 0 : volume
        return MenuBarReading(
            valueText: volume.map { Formatters.percent(Double($0)) }, fraction: shown.map(Double.init),
            warningValue: nil, symbolName: SoundRules.speakerSymbol(volume: volume, isMuted: model.isMuted),
            spokenStatus: model.isMuted ? String(localized: "muted", bundle: .module) : nil,
            reservedValueTexts: [Formatters.percent(1)])
    }

    public var detailView: AnyView {
        AnyView(
            SoundDetailView(
                model: model, microphone: microphone, appAudio: appAudio, customization: dropdownCustomization))
    }

    /// The priority lists and the options of the volume.
    public func settingsSections(in tab: SettingsTab) -> AnyView? {
        guard tab == .options else { return nil }
        return AnyView(
            SoundOptions(
                model: model, preferences: preferences, outputPriority: outputPriority, inputPriority: inputPriority
            ) { [weak self] in self?.readForSettings() })
    }

    /// Which apps the dropdown lists, and what belongs to the two shortcuts.
    public func settingsRows(in group: SettingsRowGroup) -> AnyView? {
        switch group {
        case .dropdownContents: appAudio.isSupported ? AnyView(SoundAppListRows(appAudio: appAudio)) : nil
        case .shortcut(Self.nextOutputShortcutID):
            AnyView(SoundNextOutputRow(outputs: model.outputs, preferences: preferences))
        case .shortcut(Self.micMuteShortcutID): AnyView(SoundMicMuteRow(microphone: microphone))
        default: nil
        }
    }

    /// "Open Sound Settings".
    public var menuItems: [DropdownMenuItem] {
        let openSettings = DropdownMenuItem(
            id: "soundSettings", title: LocalizedStringResource("Open Sound Settings", bundle: .soundFeature),
            symbolName: "speaker.wave.2"
        ) { SystemSettingsPage.sound.open() }
        return [openSettings]
    }

    /// Next Sound Output: switches to the next output, wrapping round.
    public var shortcuts: [FeatureShortcut] {
        let nextOutput = FeatureShortcut(
            id: Self.nextOutputShortcutID, title: LocalizedStringResource("Next Sound Output", bundle: .soundFeature)
        ) { [weak self] in self?.selectNextOutput() }
        let micMute = FeatureShortcut(
            id: Self.micMuteShortcutID, title: LocalizedStringResource("Mic Mute", bundle: .soundFeature)
        ) { [weak self] in self?.toggleMicMute() }
        return [nextOutput, micMute]
    }

    /// The notice of Mic Mute names the keys that end it.
    public func setShortcutTexts(_ text: @escaping @MainActor (_ shortcutID: String) -> String?) {
        shortcutText = text
    }

    /// The Mic Mute shortcut's saved name.
    static let micMuteShortcutID = "sound.micMute"

    /// The Next Sound Output shortcut's saved name.
    static let nextOutputShortcutID = "sound.nextOutput"

    /// Sound records no history.
    public func historyValues() -> [HistoryValue] { [] }

    /// Starts following the audio system; the shared timer isn't used.
    public func start(sampler: Sampler) {
        isRunning = true
        model.start()
        microphone.start()
    }

    /// Only looked at, Sound changes no device and no app: no chosen microphone, no Mic Mute, no
    /// priority list and no app volume is applied. All of them are once it is needed for real.
    public func setReadOnly(_ isReadOnly: Bool) {
        let wasReadOnly = model.isReadOnly
        model.isReadOnly = isReadOnly
        microphone.isReadOnly = isReadOnly
        appAudio.setReadOnly(isReadOnly)
        guard wasReadOnly, !isReadOnly, isRunning else { return }
        model.refresh()
        microphone.refresh()
        appAudio.refresh()
    }

    /// Reads the devices once for the page in Settings. Without an item in the menu bar the module
    /// doesn't run, and nothing has read them yet.
    private func readForSettings() {
        guard !isRunning else { return }
        // It may already be told to, and wait for its start while monitoring is paused.
        let wasReadOnly = model.isReadOnly
        setReadOnly(true)
        model.refresh()
        microphone.refresh()
        setReadOnly(wasReadOnly)
    }

    public func stop() {
        isRunning = false
        model.stop()
        microphone.stop()
    }

    public func detailDidOpen() {
        openDetails.open()
        model.refresh()
        microphone.refresh()
        appAudio.setDetailOpen(true)
    }

    /// Turns Mic Mute on or off, for its shortcut and the dropdown.
    func toggleMicMute() {
        microphone.toggleMicMute()
    }

    public func detailDidClose() {
        guard openDetails.close() else { return }
        appAudio.setDetailOpen(false)
    }

    /// Switches to the next output, for the Next Output shortcut.
    func selectNextOutput() {
        // The model only follows changes while an item shows, so read the outputs first.
        model.refresh()
        model.selectNextOutput(cycle: preferences.cycleOutputs)
    }

    private func headphonesDisconnected() {
        guard preferences.lowersOnHeadphonesDisconnect else { return }
        model.lowerVolume(to: Float(preferences.disconnectVolume))
    }

    /// Starts or stops finer volume steps to match the setting; asks for Accessibility
    /// permission when turned on without it.
    func updateVolumeKeys(prompting: Bool) {
        guard preferences.finerVolumeSteps else {
            volumeKeys.stop()
            preferences.volumeKeysNeedPermission = false
            return
        }
        preferences.volumeKeysNeedPermission = !(VolumeKeySteps.isAllowed(prompting: prompting) && volumeKeys.start())
    }

    /// Makes the device with `uid` the default for `scope`.
    private static func select(_ uid: String, scope: AudioScope, on hardware: (any SoundHardware)?) throws {
        guard let hardware, let device = hardware.devices(scope).first(where: { $0.uid == uid }) else { return }
        try hardware.setDefaultDevice(device.id, scope: scope)
    }
}
