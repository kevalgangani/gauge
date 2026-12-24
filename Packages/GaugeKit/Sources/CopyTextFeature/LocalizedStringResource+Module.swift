import Foundation

extension LocalizedStringResource.BundleDescription {
    /// This module's resource bundle, where its String Catalog lives.
    static var copyTextFeature: Self { .atURL(Bundle.module.bundleURL) }
}
