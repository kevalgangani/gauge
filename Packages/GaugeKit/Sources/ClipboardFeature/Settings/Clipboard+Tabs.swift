import GaugeUI
import SwiftUI

extension Clipboard {
    /// The tabs of its Settings page.
    public var tabs: [SettingsToolTab] {
        [
            SettingsToolTab(
                id: "general", title: LocalizedStringResource("General", bundle: .clipboardFeature),
                content: AnyView(GeneralTab(tool: self))),
            SettingsToolTab(
                id: "links", title: LocalizedStringResource("Links", bundle: .clipboardFeature),
                content: AnyView(LinksTab(settings: settings))),
            SettingsToolTab(
                id: "collections", title: LocalizedStringResource("Collections", bundle: .clipboardFeature),
                content: AnyView(CollectionsTab(settings: settings, summary: summary))),
            SettingsToolTab(
                id: "privacy", title: LocalizedStringResource("Privacy", bundle: .clipboardFeature),
                content: AnyView(PrivacyTab(settings: settings, pages: pages))),
        ]
    }
}
