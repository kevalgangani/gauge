import Foundation
import GaugeUI
import Observation
import SwiftUI

/// Keeps what is copied, to find and paste it again. Nothing of it leaves the Mac.
///
/// It is off until the user turns it on in Settings.
@MainActor
@Observable
public final class Clipboard: SettingsTool {
    /// The name the shortcut that shows the history is saved under.
    static let showID = "clipboard.show"
    /// The name the shortcut that pastes the next item of the queue is saved under.
    static let pasteNextID = "clipboard.pasteNext"

    let settings: ClipboardSettings
    /// Saves what is copied; nil where nothing is to be read or saved.
    @ObservationIgnored let recorder: Recorder?
    /// Leads the user to allowing it.
    @ObservationIgnored let access: AccessSetup?
    /// The window with the history.
    @ObservationIgnored let panel: ClipPanelController?
    /// Reads the text in a picture, for the search.
    @ObservationIgnored private let readText: @Sendable (URL) async -> String?

    /// The tool, with the settings saved in the standard user defaults. It keeps what is copied in `directory`, a
    /// folder of its own; with nil it reads and saves nothing. `readText` gives the text in the picture at a URL, or
    /// nil when it finds none. `giveBackFocus` closes an open dropdown of the app, gives the focus back to the app that
    /// had it before, and returns that one's process, or nil when there is nothing to give back: what is chosen in
    /// the history goes there. `openSettings` opens the tool's page in Settings.
    public convenience init(
        directory: URL?, giveBackFocus: @escaping @MainActor () -> pid_t? = { nil },
        openSettings: @escaping @MainActor () -> Void = {},
        readText: @escaping @Sendable (URL) async -> String?
    ) {
        let settings = ClipboardSettings()
        let recorder = directory.map {
            Recorder(mac: .live, settings: settings, store: ClipStore(directory: $0))
        }
        self.init(
            settings: settings, recorder: recorder,
            desktop: PanelDesktop(giveBackFocus: giveBackFocus, openSettings: openSettings),
            readText: readText)
    }

    init(
        settings: ClipboardSettings, recorder: Recorder? = nil, desktop: PanelDesktop = PanelDesktop(),
        readText: @escaping @Sendable (URL) async -> String?
    ) {
        self.settings = settings
        self.recorder = recorder
        self.readText = readText
        panel = recorder.map { recorder in
            // Over the panel, which stays open when several items can't be pasted together.
            let notices = NoticePanel(level: .popUpMenu)
            let paster = Paster(mac: recorder.mac, settings: settings) {
                notices.show(ClipboardNoticeView(notice: $0), for: $0.duration)
            }
            let model = PanelModel(
                store: recorder.store, recorder: recorder, paster: paster, settings: settings,
                openURL: desktop.openURL)
            return ClipPanelController(model: model, desktop: desktop)
        }
        access = recorder.map { AccessSetup(recorder: $0) }
        recorder?.onStatusChange = { [weak access] _ in access?.follow() }
    }

    /// Whether the tool is on. Setting it saves it, and starts or stops the saving. Turned on without macOS's
    /// permission, it explains how to give that.
    public var isEnabled: Bool {
        get { settings.isEnabled }
        set {
            let isTurnedOn = newValue && !settings.isEnabled
            settings.isEnabled = newValue
            apply()
            if isTurnedOn { access?.open() }
        }
    }

    /// Starts or stops the saving to match the settings. Turned off, it has no history open.
    public func apply() {
        recorder?.apply()
        if !settings.isEnabled { panel?.close() }
    }

    /// Waits for the copy that is being saved, and ends all else.
    public func flush() async { await recorder?.flush() }

    /// Whether the sheet about macOS's permission is open.
    public var isSettingUp: Bool {
        get { access?.isOpen == true }
        set { if !newValue { access?.close() } }
    }

    /// The sheet about macOS's permission.
    public var setup: AnyView { AnyView(access.map { AccessSheet(access: $0) }) }

    /// What its shortcuts do. Until there is a queue to paste from, the keys of Paste Next stay with other apps, as
    /// both do while the tool is off.
    public var shortcuts: [FeatureShortcut] {
        [
            FeatureShortcut(
                id: Self.showID, title: LocalizedStringResource("Show History", bundle: .clipboardFeature),
                detail: LocalizedStringResource(
                    """
                    Works in any app, instead of what the app does with these keys. ⇧⌘V is often Paste and Match Style.
                    """, bundle: .clipboardFeature),
                isActive: { [settings] in settings.isEnabled }, action: { [panel] in panel?.toggle() }),
            FeatureShortcut(
                id: Self.pasteNextID, title: LocalizedStringResource("Paste Next", bundle: .clipboardFeature),
                detail: LocalizedStringResource(
                    "Pastes the next item of the queue, in any app.", bundle: .clipboardFeature),
                isActive: { false }, action: {}),
        ]
    }

    /// The tabs of its Settings page.
    public var tabs: [SettingsToolTab] {
        let general = LocalizedStringResource("General", bundle: .clipboardFeature)
        return [SettingsToolTab(id: "general", title: general, content: AnyView(GeneralTab(settings: settings)))]
    }
}
