import Foundation
import Testing

/// Pins the Info.plist key that keeps macOS from opening AutoFill's window beside Gauge's text fields. In a hosted test
/// `Bundle.main` is Gauge.app.
struct InfoPlistAutoFillTests {
    @Test func onlyAMarkedFieldTakesAOneTimeCode() {
        let info = Bundle.main.infoDictionary ?? [:]
        #expect(info["NSAutoFillRequiresTextContentTypeForOneTimeCodeOnMac"] as? Bool == true)
    }
}
