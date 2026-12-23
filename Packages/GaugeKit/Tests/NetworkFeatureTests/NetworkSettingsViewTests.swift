import AppKit
import Foundation
import SwiftUI
import Testing

@testable import NetworkFeature

@Suite @MainActor final class NetworkSettingsViewTests {
    /// Suites handed out by this test's helpers; cleared when the test's suite instance goes away.
    private var suiteNames: [String] = []

    isolated deinit {
        for name in suiteNames { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
    }

    private let location = FakeLocationAccess()

    private func makeView(
        showWiFiName: Bool, denied: Bool, test: String = #function
    ) throws -> NetworkSettingsView {
        let (defaults, name) = try testDefaults(test, variant: "\(showWiFiName)\(denied)")
        suiteNames.append(name)
        let preferences = NetworkPreferences(defaults: defaults)
        preferences.showWiFiName = showWiFiName
        location.isDenied = denied
        return NetworkSettingsView(preferences: preferences, locationAccess: location)
    }

    @Test(arguments: [(false, false, false), (false, true, false), (true, false, false), (true, true, true)])
    func locationOffNoteShowsOnlyWhenTheNameIsOnButLocationIsDenied(
        _ showWiFiName: Bool, _ denied: Bool, _ expected: Bool
    ) throws {
        #expect(try makeView(showWiFiName: showWiFiName, denied: denied).showsLocationOffNote == expected)
    }

    @Test func locationIsNotAskedWhileTheNameIsOff() throws {
        let view = try makeView(showWiFiName: false, denied: true)
        _ = view.showsLocationOffNote
        #expect(location.deniedReads == 0)
        #expect(location.requestCount == 0)
    }

    @Test func privacySettingsURLOpensLocationServices() {
        #expect(
            NetworkSettingsView.locationPrivacyURL.absoluteString
                == "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")
    }

    @Test func rendersWithTheNote() throws {
        let view = try makeView(showWiFiName: true, denied: true)
        #expect(NSHostingView(rootView: Form { view }).fittingSize.height > 0)
    }
}

@Suite @MainActor struct NetworkPublicAddressSettingTests {
    @Test func footnoteNamesTheServiceAndWhenItIsAsked() {
        #expect(
            String(localized: NetworkSettingsView.publicAddressFootnote)
                == """
                Gauge asks geojs.io for your public address every 10 minutes and when your network changes. \
                The IPv6 address is read from this Mac when possible.
                """)
    }
}
