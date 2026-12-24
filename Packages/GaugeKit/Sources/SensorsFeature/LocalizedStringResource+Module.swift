import Foundation

extension LocalizedStringResource.BundleDescription {
    /// This module's resource bundle, where its String Catalog lives.
    static var sensorsFeature: Self { .atURL(Bundle.module.bundleURL) }
}

/// A text of this module.
func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
    LocalizedStringResource(key, bundle: .sensorsFeature)
}
