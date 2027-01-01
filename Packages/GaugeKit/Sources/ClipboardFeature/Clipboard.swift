import Foundation
import GaugeUI
import Observation
import SwiftUI

/// Keeps what is copied, to find and paste it again. Nothing of it leaves the Mac.
///
/// It is off until the user turns it on in Settings. Nothing is saved or shown yet: this is its place in the
/// app, with its settings.
@MainActor
@Observable
public final class Clipboard: SettingsTool {
    /// The name the shortcut that shows the history is saved under.
    static let showID = "clipboard.show"
    /// The name the shortcut that pastes the next item of the queue is saved under.
    static let pasteNextID = "clipboard.pasteNext"

    let settings: ClipboardSettings
    /// Reads the text in a picture, for the search.
    @ObservationIgnored private let readText: @Sendable (URL) async -> String?

    /// The tool, with the settings saved in the standard user defaults. `readText` gives the text in the picture
    /// at a URL, or nil when it finds none.
    public convenience init(readText: @escaping @Sendable (URL) async -> String?) {
        self.init(settings: ClipboardSettings(), readText: readText)
    }

    init(settings: ClipboardSettings, readText: @escaping @Sendable (URL) async -> String?) {
        self.settings = settings
        self.readText = readText
    }

    /// Whether the tool is on. Setting it saves it.
    public var isEnabled: Bool {
        get { settings.isEnabled }
        set { settings.isEnabled = newValue }
    }

    /// Nothing runs yet.
    public func apply() {}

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
