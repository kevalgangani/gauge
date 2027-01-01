import Foundation

/// A keyboard shortcut a feature offers for an action of its own, such as switching the sound
/// output. The app lists it under Edit Shortcuts in Settings → General, and runs `action` when it
/// is pressed anywhere, whether or not the feature's items are shown.
public struct FeatureShortcut: Identifiable {
    /// The shortcut's stable, app-wide name, saved with the keys chosen: never change it.
    public let id: String
    /// What it does, as Settings lists it, for example "Next Sound Output".
    public let title: LocalizedStringResource
    /// What the page of a tool with several says below the title; nil for nothing.
    public let detail: LocalizedStringResource?
    /// Whether the keys do something now. Otherwise they are left to other apps.
    public let isActive: @MainActor () -> Bool
    /// Runs when the shortcut is pressed.
    public let action: @MainActor () -> Void

    /// Creates a shortcut named `id`.
    public init(
        id: String, title: LocalizedStringResource, detail: LocalizedStringResource? = nil,
        isActive: @escaping @MainActor () -> Bool = { true }, action: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.isActive = isActive
        self.action = action
    }
}
