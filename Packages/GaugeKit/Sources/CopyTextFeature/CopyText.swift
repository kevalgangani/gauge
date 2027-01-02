import AppKit
import GaugeUI
import Observation
import SwiftUI

/// Copies the text in an area of the screen: a shortcut or a click in the menu bar, a selection, and the text is
/// on the clipboard. Its menu takes screenshots as well.
///
/// It is off until the user turns it on in Settings, and does nothing between two uses.
@MainActor
@Observable
public final class CopyText: SettingsTool {
    /// What it asks the Mac. Tests answer themselves.
    struct Mac {
        var mayTakePictures: @MainActor () -> Bool = { CGPreflightScreenCaptureAccess() }
        var askForPermission: @MainActor () -> Void = {
            // Puts Gauge in the list, and asks the first time.
            CGRequestScreenCaptureAccess()
            SystemSettingsPage.screenRecording.open()
        }
        var chooseArea: @MainActor () async -> URL? = { await ScreenArea.choose() }
        var read: @MainActor (URL, [MixedScript]) async throws -> ReadText = {
            try await TextReadingHelper.readInOwnProcess($0, $1)
        }
        var prepare: @MainActor ([MixedScript]) async -> Void = { await TextReadingHelper.prepare($0) }
        /// A picture for a screenshot; nil when it was cancelled.
        var takePicture: @MainActor (Screenshot) async -> URL? = { await $0.take() }
        /// Puts a picture on the clipboard, and says whether it could.
        var copyPicture: @MainActor (URL) -> Bool = { Screenshot.copy($0) }
        var discard: @MainActor (URL) -> Void = { ScreenArea.discard($0) }
        var copy: @MainActor (String) -> Void = { CopyText.copy($0) }
        var show: @MainActor (CopyTextNotice) -> Void
        /// Takes away what is shown.
        var hide: @MainActor () -> Void
    }

    /// How long reading takes before the user is told that it does.
    static let patience: Duration = .seconds(1)
    /// The name its shortcut is saved under.
    static let shortcutID = "copyText.area"

    let settings: CopyTextSettings
    @ObservationIgnored private let mac: Mac
    /// Whether an area is being chosen or read. Asked again meanwhile, the tool does nothing.
    @ObservationIgnored private var isBusy = false

    /// The tool, with the settings saved in the standard user defaults.
    public convenience init() {
        let panel = NoticePanel()
        self.init(
            settings: CopyTextSettings(),
            mac: Mac(
                show: { panel.show(CopyTextNoticeView(notice: $0), for: $0.duration, saying: $0.spoken) },
                hide: { panel.hide() }))
    }

    init(settings: CopyTextSettings, mac: Mac) {
        self.settings = settings
        self.mac = mac
    }

    /// Whether the tool is on. Setting it saves it, and turning it on has macOS get ready for the first text.
    public var isEnabled: Bool {
        get { settings.isEnabled }
        set {
            let isTurnedOn = newValue && !settings.isEnabled
            settings.isEnabled = newValue
            if isTurnedOn { Task { [mac, settings] in await mac.prepare(settings.mixedScripts) } }
        }
    }

    /// Nothing runs between two uses.
    public func apply() {}

    /// The shortcut that starts it, which works while the tool is on.
    public var shortcuts: [FeatureShortcut] {
        let copy = FeatureShortcut(
            id: Self.shortcutID, title: LocalizedStringResource("Copy Text", bundle: .copyTextFeature),
            isActive: { [weak self] in self?.isEnabled == true },
            action: { [weak self] in Task { await self?.run() } })
        return [copy]
    }

    /// Its Settings page.
    public var tabs: [SettingsToolTab] {
        let page = CopyTextSettingsView(
            settings: settings, mayTakePictures: mac.mayTakePictures, askForPermission: mac.askForPermission,
            prepare: { [mac] script in Task { await mac.prepare([script]) } })
        let title = LocalizedStringResource("Copy Text", bundle: .copyTextFeature)
        return [SettingsToolTab(id: "copyText", title: title, content: AnyView(page))]
    }

    /// Lets the user choose an area, and copies its text.
    func run() async {
        guard isEnabled, mayStart() else { return }
        isBusy = true
        defer { isBusy = false }
        guard let file = await mac.chooseArea() else { return }
        defer { mac.discard(file) }
        let wait = Task { [mac] in
            try await Task.sleep(for: Self.patience)
            // The text can be there by the time this goes on.
            try Task.checkCancellation()
            mac.show(.reading)
        }
        let found = try? await mac.read(file, settings.mixedScripts)
        wait.cancel()
        guard let found else { return mac.show(.failed) }
        guard let text = found.clipboardText(joinsLines: settings.joinsLines) else { return mac.show(.nothing) }
        copyAgain(text)
    }

    /// Puts `text` on the clipboard, and at the top of the recent ones.
    func copyAgain(_ text: String) {
        mac.copy(text)
        settings.remember(text)
        // Without a notice of its own, the one about reading would stay.
        if settings.showsNotice { mac.show(.copied(text)) } else { mac.hide() }
    }

    /// Puts `text` on the clipboard, and beside it the bundle id of the app it is from.
    static func copy(
        _ text: String, to pasteboard: NSPasteboard = .general, from source: String? = Bundle.main.bundleIdentifier
    ) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        if let source { pasteboard.setString(source, forType: .source) }
    }

    /// Takes a screenshot, and puts it on the clipboard.
    func capture(_ kind: Screenshot) async {
        guard mayStart() else { return }
        isBusy = true
        defer { isBusy = false }
        guard let file = await mac.takePicture(kind) else {
            // Only the whole screen can't be cancelled.
            if kind == .screen { mac.show(.screenshotFailed) }
            return
        }
        defer { mac.discard(file) }
        guard mac.copyPicture(file) else { return mac.show(.screenshotFailed) }
        if settings.showsNotice { mac.show(.screenshotCopied) }
    }

    /// Whether nothing else is under way and macOS lets Gauge see the screen; asks for that if not.
    private func mayStart() -> Bool {
        guard !isBusy else { return false }
        if mac.mayTakePictures() { return true }
        mac.show(.needsPermission)
        mac.askForPermission()
        return false
    }
}
