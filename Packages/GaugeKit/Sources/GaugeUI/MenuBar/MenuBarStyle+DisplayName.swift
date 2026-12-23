import Foundation
import GaugeCore

extension MenuBarStyle {
    /// User-visible name of the style, for pickers in Settings.
    public var displayName: LocalizedStringResource {
        switch self {
        case .value: LocalizedStringResource("Symbol & Value", bundle: Self.catalog)
        case .labelValue: LocalizedStringResource("Label & Value", bundle: Self.catalog)
        case .graph: LocalizedStringResource("Graph", bundle: Self.catalog)
        case .ring: LocalizedStringResource("Ring", bundle: Self.catalog)
        case .bar: LocalizedStringResource("Bar", bundle: Self.catalog)
        case .histogram: LocalizedStringResource("Histogram", bundle: Self.catalog)
        case .text: LocalizedStringResource("Text", bundle: Self.catalog)
        case .stack: LocalizedStringResource("Stack", bundle: Self.catalog)
        }
    }

    /// GaugeUI's string catalog.
    private static var catalog: LocalizedStringResource.BundleDescription {
        .atURL(Bundle.module.bundleURL)
    }
}
