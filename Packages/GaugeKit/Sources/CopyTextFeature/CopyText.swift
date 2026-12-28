import AppKit
import GaugeUI
import Observation
import SwiftUI

/// Copies the text in an area of the screen: a shortcut, a selection, and the text is on the clipboard.
///
/// It is off until the user turns it on in Settings, and does nothing until its shortcut is pressed.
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
        var read: @MainActor (URL) async throws -> ReadText = { try await TextReadingHelper.readInOwnProcess($0) }
        var prepare: @MainActor () async -> Void = { await TextReadingHelper.prepare() }
        var discard: @MainActor (URL) -> Void = { ScreenArea.discard($0) }
        var copy: @MainActor (String) -> Void = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        var show: @MainActor (CopyTextNotice) -> Void
        /// Takes away what is shown.
        var hide: @MainActor () -> Void
    }

    /// How long reading takes before the user is told that it does.
    static let patience: Duration = .seconds(1)

    let settings: CopyTextSettings
    @ObservationIgnored private let mac: Mac
    /// Whether an area is being chosen or read. Pressed again meanwhile, the shortcut does nothing.
    @ObservationIgnored private var isBusy = false

    /// The tool, with the settings saved in the standard user defaults.
    public convenience init() {
        let panel = NoticePanel()
        self.init(
            settings: CopyTextSettings(),
            mac: Mac(
                show: { panel.show(CopyTextNoticeView(notice: $0), for: $0.duration) }, hide: { panel.hide() }))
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
            if isTurnedOn { Task { [mac] in await mac.prepare() } }
        }
    }

    /// Nothing runs between two uses.
    public func apply() {}

    /// The shortcut that starts it, which works while the tool is on.
    public var shortcuts: [FeatureShortcut] {
        let copy = FeatureShortcut(
            id: "copyText.area", title: LocalizedStringResource("Copy Text", bundle: .copyTextFeature),
            isActive: { [weak self] in self?.isEnabled == true },
            action: { [weak self] in Task { await self?.run() } })
        return [copy]
    }

    /// Its Settings page.
    public var tabs: [SettingsToolTab] {
        let page = CopyTextSettingsView(settings: settings, mayTakePictures: mac.mayTakePictures) { [mac] in
            mac.askForPermission()
        }
        let title = LocalizedStringResource("Copy Text", bundle: .copyTextFeature)
        return [SettingsToolTab(id: "copyText", title: title, content: AnyView(page))]
    }

    /// Lets the user choose an area, and copies its text.
    func run() async {
        guard isEnabled, !isBusy else { return }
        guard mac.mayTakePictures() else {
            mac.show(.needsPermission)
            return mac.askForPermission()
        }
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
        let found = try? await mac.read(file)
        wait.cancel()
        guard let found else { return mac.show(.failed) }
        guard let text = found.clipboardText(joinsLines: settings.joinsLines) else { return mac.show(.nothing) }
        mac.copy(text)
        // Without a notice of its own, the one about reading would stay.
        if settings.showsNotice { mac.show(.copied(text)) } else { mac.hide() }
    }
}
