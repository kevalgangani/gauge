import Foundation
import ObjectiveC

/// What Gauge.app says in its Info.plist and macOS acts on in windows. The package's tests run in a program of Xcode
/// that doesn't say it.
enum InfoOfTheApp {
    /// App/Gauge/Info.plist has it, which the app's tests pin.
    private static let keys = ["NSAutoFillRequiresTextContentTypeForOneTimeCodeOnMac"]

    /// Says it from the first use until the tests are over.
    static let applies: Void = {
        let selector = #selector(getter: Bundle.infoDictionary)
        guard let method = class_getInstanceMethod(Bundle.self, selector) else { return }
        typealias Real = @convention(c) (Bundle, Selector) -> NSDictionary?
        let real = unsafeBitCast(method_getImplementation(method), to: Real.self)
        let answer: @convention(block) (Bundle) -> NSDictionary? = { bundle in
            let info = real(bundle, selector)
            guard bundle == .main else { return info }
            let all = NSMutableDictionary(dictionary: info ?? [:])
            for key in keys { all[key] = true }
            return all
        }
        method_setImplementation(method, imp_implementationWithBlock(answer))
    }()
}
