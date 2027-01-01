import Foundation
import GaugeUI
import Observation
import SwiftUI

/// Keeps what is copied, to find and paste it again. Nothing of it leaves the Mac.
///
/// It is off until the user turns it on in Settings. What it saves isn't shown anywhere yet.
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
    /// Finds the text in the pictures of the history; nil where nothing is saved.
    @ObservationIgnored let imageText: ImageTextReader?

    /// The tool, with the settings saved in the standard user defaults. It keeps what is copied in `directory`, a
    /// folder of its own; with nil it reads and saves nothing. `readText` gives the text in the picture at a URL:
    /// empty when there is none, and nil when it got no answer. It throws when it couldn't begin.
    public convenience init(directory: URL?, readText: @escaping @Sendable (URL) async throws -> String?) {
        let settings = ClipboardSettings()
        let store = directory.map { ClipStore(directory: $0) }
        let recorder = store.map { Recorder(mac: .live, settings: settings, store: $0) }
        self.init(settings: settings, recorder: recorder, store: store, readText: readText)
    }

    init(
        settings: ClipboardSettings, recorder: Recorder? = nil, store: ClipStore? = nil,
        isLowPower: @escaping () -> Bool = { ProcessInfo.processInfo.isLowPowerModeEnabled },
        temporaryFolder: URL = ImageTextReader.standardFolder,
        readText: @escaping @Sendable (URL) async throws -> String?
    ) {
        self.settings = settings
        self.recorder = recorder
        imageText = store.map {
            ImageTextReader(
                store: $0, settings: settings, read: readText, isLowPower: isLowPower, folder: temporaryFolder)
        }
        access = recorder.map { AccessSetup(recorder: $0) }
        recorder?.onStatusChange = { [weak access, weak imageText] status in
            access?.follow()
            imageText?.isPaused = status == .paused
        }
        recorder?.onSave = { [weak imageText] clip in if clip.kind == .image { imageText?.apply() } }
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

    /// Starts or stops the saving, and the reading of pictures, to match the settings.
    public func apply() {
        recorder?.apply()
        imageText?.apply()
    }

    /// Waits for the copy that is being saved, and ends all else.
    public func flush() async {
        let ending = Task { [imageText] in await imageText?.flush() }
        await recorder?.flush()
        await ending.value
    }

    /// Whether the sheet about macOS's permission is open.
    public var isSettingUp: Bool {
        get { access?.isOpen == true }
        set { if !newValue { access?.close() } }
    }

    /// The sheet about macOS's permission.
    public var setup: AnyView { AnyView(access.map { AccessSheet(access: $0) }) }

    /// What its shortcuts do. Settings records their keys already; until there is a history to show and a queue
    /// to paste from, neither is active, so the keys stay with other apps.
    public var shortcuts: [FeatureShortcut] {
        [
            FeatureShortcut(
                id: Self.showID, title: LocalizedStringResource("Show History", bundle: .clipboardFeature),
                detail: LocalizedStringResource(
                    """
                    Works in any app, instead of what the app does with these keys. ⇧⌘V is often Paste and Match Style.
                    """, bundle: .clipboardFeature),
                isActive: { false }, action: {}),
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
