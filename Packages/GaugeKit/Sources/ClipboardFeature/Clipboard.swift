import Foundation
import GaugeUI
import Observation
import SwiftUI

/// Keeps what is copied, to find and paste it again. Nothing of it leaves the Mac, except that copied links are opened
/// for a preview once the user agreed to that.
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
    /// Finds the text in the pictures of the history; nil where nothing is saved.
    @ObservationIgnored let imageText: ImageTextReader?
    /// Pastes for the panel and the queue, one after the other; nil without a recorder, as all below.
    @ObservationIgnored let paster: Paster?
    /// Loads the previews of links; nil where nothing is to be asked of the internet.
    @ObservationIgnored let links: LinkPreviews?
    /// The window with the history.
    @ObservationIgnored let panel: ClipPanelController?
    /// The items that are pasted in turn.
    @ObservationIgnored let queue: PasteQueue?
    /// Shows them.
    @ObservationIgnored let queueBox: QueueBoxController?
    /// Opens the history at the edge of the screen; nil where there is none.
    @ObservationIgnored let edge: EdgeWatcher?

    /// The tool, with the settings saved in the standard user defaults. It keeps what is copied in `directory`, a
    /// folder of its own; with nil it reads and saves nothing. `readText` gives the text in the picture at a URL:
    /// empty when there is none, and nil when it got no answer. It throws when it couldn't begin. `readTextNow`
    /// does the same while the user waits for it, and is the same if none is given. `giveBackFocus`
    /// closes an open dropdown of the app, gives the focus back to the app that had it before, and returns that one's
    /// process, or nil when there is nothing to give back: what is chosen in the history goes there. `openSettings`
    /// opens the tool's page in Settings.
    public convenience init(
        directory: URL?, giveBackFocus: @escaping @MainActor () -> pid_t? = { nil },
        openSettings: @escaping @MainActor () -> Void = {},
        readText: @escaping @Sendable (URL) async throws -> String?,
        readTextNow: (@Sendable (URL) async throws -> String?)? = nil
    ) {
        let settings = ClipboardSettings()
        let store = directory.map { ClipStore(directory: $0) }
        let helper = PictureHelper()
        let recorder = store.map { Recorder(mac: .live, settings: settings, store: $0, helper: helper) }
        self.init(
            settings: settings, recorder: recorder, store: store,
            links: store.map { LinkPreviews(store: $0, settings: settings, helper: helper) },
            desktop: PanelDesktop(giveBackFocus: giveBackFocus, openSettings: openSettings),
            edgeDesktop: EdgeDesktop(), helper: helper, readText: readText, readTextNow: readTextNow)
    }

    init(
        settings: ClipboardSettings, recorder: Recorder? = nil, store: ClipStore? = nil, paster: Paster? = nil,
        links: LinkPreviews? = nil, desktop: PanelDesktop = PanelDesktop(),
        queueDesktop: QueueDesktop = QueueDesktop(), edgeDesktop: EdgeDesktop? = nil,
        isLowPower: @escaping () -> Bool = { ProcessInfo.processInfo.isLowPowerModeEnabled },
        temporaryFolder: URL = ImageTextReader.standardFolder, helper: PictureHelper = PictureHelper(),
        readText: @escaping @Sendable (URL) async throws -> String?,
        readTextNow: (@Sendable (URL) async throws -> String?)? = nil
    ) {
        self.settings = settings
        self.recorder = recorder
        self.links = links
        imageText = store.map {
            ImageTextReader(
                store: $0, settings: settings, read: readText, readNow: readTextNow, isLowPower: isLowPower,
                folder: temporaryFolder)
        }
        let paster = recorder.map { paster ?? Self.makePaster(mac: $0.mac, settings: settings) }
        self.paster = paster
        paster?.recorder = recorder
        recorder?.onFailedClearing = { [weak paster] in paster?.explain(.notCleared($0)) }
        panel = recorder.flatMap { recorder in
            paster.map { paster in
                let model = PanelModel(
                    store: recorder.store, recorder: recorder, paster: paster, settings: settings,
                    openURL: desktop.openURL)
                let panel = ClipPanelController(model: model, desktop: desktop, helper: helper)
                model.refresh = { [links] in await links?.refresh($0) ?? nil }
                model.wasEdited = { [links] in links?.load($0) }
                panel.onOpen = { [links] in links?.retryWaiting() }
                return panel
            }
        }
        let queue = recorder.flatMap { recorder in
            paster.map { PasteQueue(recorder: recorder, paster: $0) }
        }
        self.queue = queue
        queueBox = queue.map {
            QueueBoxController(queue: $0, settings: settings, desktop: queueDesktop, helper: helper)
        }
        edge = edgeDesktop.flatMap { [settings, panel] desktop in
            panel.map { panel in
                EdgeWatcher(
                    settings: settings, desktop: desktop, isOpen: { panel.model.isOpen }, open: { panel.open() })
            }
        }
        access = recorder.map { AccessSetup(recorder: $0) }
        recorder?.onStatusChange = { [weak access, weak imageText] status in
            access?.follow()
            imageText?.isPaused = status == .paused
        }
        recorder?.onSave = { [weak self] in self?.wasSaved($0) }
        if let panel { connect(panel) }
    }

    /// One that says on the screen what couldn't be pasted.
    private static func makePaster(mac: Mac, settings: ClipboardSettings) -> Paster {
        // Over the panel, which stays open when several items can't be pasted together.
        let notices = NoticePanel(level: .popUpMenu)
        return Paster(
            mac: mac, settings: settings,
            show: { notices.show(ClipboardNoticeView(notice: $0), for: $0.duration) }, hide: { notices.hide() })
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

    /// Whether the history can open at the edge of the screen now. It can't with a hidden Dock at the bottom.
    var canOpenAtEdge: Bool { edge?.isPossible ?? true }

    /// Asks again how the Dock is set, for ``canOpenAtEdge``. To be called when the tab with that setting appears, as
    /// macOS may not have told of a change.
    func checkEdge() { edge?.apply() }

    /// Starts or stops the saving, the reading of pictures and the previews to match the settings. Turned off, it has
    /// no history open and no queue, and keeps none of their pictures in memory.
    public func apply() {
        recorder?.apply()
        imageText?.apply()
        links?.apply()
        edge?.apply()
        guard !settings.isEnabled else { return }
        panel?.close()
        queue?.turnOff()
        panel?.forgetPictures()
    }

    /// In a process that was started only to make a picture small: does so and ends it. Call it before anything else of
    /// the app starts.
    public nonisolated static func makePictureSmallIfAsked() { PictureHelper.runIfAsked() }

    /// Waits for the copy that is being saved, and ends all else.
    public func flush() async {
        queue?.turnOff()
        let ending = Task { [imageText] in await imageText?.flush() }
        await recorder?.flush()
        // The last copy may have been a link.
        await links?.flush()
        await ending.value
    }

    /// Whether the sheet about macOS's permission is open.
    public var isSettingUp: Bool {
        get { access?.isOpen == true }
        set { if !newValue { access?.close() } }
    }

    /// The sheet about macOS's permission.
    public var setup: AnyView { AnyView(access.map { AccessSheet(access: $0) }) }

    /// What its shortcuts do. While the queue is empty, the keys of Paste Next stay with other apps, as both do while
    /// the tool is off.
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
                isActive: { [settings, queue] in settings.isEnabled && queue?.entries.isEmpty == false },
                action: { [queue] in _ = queue?.press() }),
        ]
    }

    /// The tabs of its Settings page.
    public var tabs: [SettingsToolTab] {
        let general = LocalizedStringResource("General", bundle: .clipboardFeature)
        let links = LocalizedStringResource("Links", bundle: .clipboardFeature)
        return [
            SettingsToolTab(id: "general", title: general, content: AnyView(GeneralTab(settings: settings))),
            SettingsToolTab(id: "links", title: links, content: AnyView(LinksTab(settings: settings))),
        ]
    }
}
