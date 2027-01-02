import SwiftUI

/// A tool of Gauge's that isn't a menu bar item, such as the App Switcher: it can be turned on
/// and off and has a Settings page of its own.
@MainActor
public protocol SettingsTool: AnyObject {
    /// Whether the tool is on.
    var isEnabled: Bool { get set }
    /// The tabs of its Settings page, in order.
    var tabs: [SettingsToolTab] { get }
    /// What it does by a shortcut that Settings records, above its rows.
    var shortcuts: [FeatureShortcut] { get }
    /// Starts or stops the tool to match its settings. Call once launch has finished.
    func apply()
    /// Whether ``setup`` is shown over Settings, which sets it to false when the user closes that. Observable.
    /// False by default.
    var isSettingUp: Bool { get set }
    /// What a sheet says while the tool can't work yet, such as how to allow it in System Settings.
    var setup: AnyView { get }
    /// Ends the tool's work and waits for what it is saving. Called when Gauge quits.
    func flush() async
}

extension SettingsTool {
    /// None, for a tool that records its own or has none.
    public var shortcuts: [FeatureShortcut] { [] }
    /// Never, for a tool that has nothing to explain.
    public var isSettingUp: Bool {
        get { false }
        // swiftlint:disable:next unused_setter_value
        set {}
    }
    /// Nothing.
    public var setup: AnyView { AnyView(EmptyView()) }
    /// Nothing, for a tool that saves only its settings.
    public func flush() async {}
}

/// One tab of a ``SettingsTool``'s page.
@MainActor
public struct SettingsToolTab: Identifiable {
    /// Stable identifier, unique within the tool.
    public let id: String
    /// The tab's name.
    public let title: LocalizedStringResource
    /// The tab's rows, in grouped `Section`s, without a `Form`.
    public let content: AnyView

    /// Creates a tab.
    public init(id: String, title: LocalizedStringResource, content: AnyView) {
        self.id = id
        self.title = title
        self.content = content
    }
}
