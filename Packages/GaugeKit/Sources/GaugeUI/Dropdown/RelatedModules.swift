import GaugeCore
import SwiftUI

/// Another module a dropdown shows one line of, such as the GPU in CPU's: its name and value,
/// opening its dropdown when clicked.
public struct RelatedModule: Sendable, Equatable {
    /// The ``DropdownSection`` the line is, in the dropdown that shows it.
    public let sectionID: String
    /// The module the line is about.
    public let featureID: FeatureID

    /// Creates a related module.
    public init(sectionID: String, featureID: FeatureID) {
        self.sectionID = sectionID
        self.featureID = featureID
    }
}

/// What a related module's line shows.
public struct RelatedSummary: Sendable, Equatable {
    /// The module's name.
    public let title: LocalizedStringResource
    /// The module's symbol.
    public let symbolName: String
    /// The module's ``Feature/relatedValue``.
    public let value: String?

    /// Creates a summary.
    public init(title: LocalizedStringResource, symbolName: String, value: String?) {
        self.title = title
        self.symbolName = symbolName
        self.value = value
    }
}

/// How a dropdown reaches other modules, which it can't import. The app sets it as
/// `\.relatedModules` on every dropdown.
public struct RelatedModulesAction: Sendable {
    /// What to show of a module, or nil when it is off or not on this Mac. Called while
    /// rendering, so the line follows the module's value.
    public let summary: @MainActor (FeatureID) -> RelatedSummary?
    /// Shows a module's dropdown in place of the one on screen.
    public let open: @MainActor (FeatureID) -> Void

    /// Creates an action.
    public init(
        summary: @escaping @MainActor (FeatureID) -> RelatedSummary?, open: @escaping @MainActor (FeatureID) -> Void
    ) {
        self.summary = summary
        self.open = open
    }

    /// Knows no other module, as in previews and tests.
    static let none = RelatedModulesAction(summary: { _ in nil }, open: { _ in })
}

extension EnvironmentValues {
    /// How a dropdown shows and opens related modules; without the app it knows none.
    @Entry public var relatedModules = RelatedModulesAction.none
}
