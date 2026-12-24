import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import Gauge

@Suite @MainActor struct AboutPaneTests {
    @Test func iconComesFromTheBundleAsFinderShowsIt() {
        let icon = AboutPane.appIcon(bundlePath: Bundle.main.bundlePath)
        #expect(icon.size.width > 0)
        #expect(icon !== NSApp.applicationIconImage)
        // Already a bitmap, so SwiftUI can't fall back to Icon Services' placeholder.
        #expect(!icon.representations.contains { String(describing: type(of: $0)).contains("ISIcon") })
    }

    @Test func iconFallsBackToTheApplicationIconWithoutABundle() {
        #expect(AboutPane.appIcon(bundlePath: "/private/tmp/gauge-no-such-bundle.app") === NSApp.applicationIconImage)
    }
}

/// Pins what is on the About page, as VoiceOver finds it, and what its controls do.
@Suite(.serialized) @MainActor struct AboutPageTests {
    private let updater = FakeUpdater()

    private func page(isConfigured: Bool = true) -> HostedView {
        let updates = UpdatesModel(updater: updater, isConfigured: isConfigured, appVersion: "1.7.0")
        return HostedView(AboutPane().environment(updates), width: 686)
    }

    @Test func everythingIsThere() async throws {
        let elements = try await page().elements()
        let spoken = elements.map(\.spoken)
        for text in [
            "Gauge", "Updates", "Gauge 1.7.0", "Never checked for updates", "What's new", "Source code", "Licence",
            "MIT", "Open-source packages", "Wrong word or translation",
        ] {
            #expect(spoken.contains(text), "\(text)")
        }
        #expect(spoken.contains { $0.hasPrefix("Version ") })
        let buttons = elements.filter(\.isButton).map(\.label)
        #expect(
            buttons == [
                "Check Now", "Open What's New", "Open GitHub", "Report a wrong word or translation",
                "Show Open-Source Packages", "Quit Gauge",
            ])
        #expect(elements.last { $0.isButton }?.help == "Quitting removes Gauge from the menu bar.")
        // "Later" in the design.
        #expect(!spoken.contains { $0.contains("Install updates") })
    }

    @Test func checkNowChecksAndTheSwitchIsSaved() async throws {
        updater.canCheckForUpdates = true
        let page = page()
        try #require(try await page.element("Check Now")).press { updater.checkCount == 1 }
        #expect(updater.checkCount == 1)
        let toggle = try await page.elements().first { $0.role == NSAccessibility.Role.checkBox.rawValue }
        try #require(toggle).press { updater.automaticallyChecksForUpdates }
        #expect(updater.automaticallyChecksForUpdates)
    }

    @Test func thePageFollowsACheckAndOffersTheUpdate() async throws {
        let page = page()
        updater.state = .checking
        updater.onStateChange?()
        var elements = try await page.elements { $0.contains { $0.spoken == "Checking for updates" } }
        #expect(elements.contains { $0.spoken == "Checking for updates" })
        #expect(elements.first { $0.label == "Check Now" }?.isEnabled == false)
        updater.state = .available(version: "2.0.0")
        updater.canCheckForUpdates = true
        updater.onStateChange?()
        elements = try await page.elements { $0.contains { $0.spoken == "Gauge 2.0.0 is available" } }
        #expect(elements.contains { $0.spoken == "Gauge 2.0.0 is available" })
        #expect(elements.first { $0.label == "Show Update" }?.isEnabled == true)
        #expect(!elements.contains { $0.label == "Check Now" })
    }

    /// As every debug build.
    @Test func aBuildWithoutUpdatesSaysSo() async throws {
        updater.canCheckForUpdates = true
        let elements = try await page(isConfigured: false).elements()
        #expect(elements.contains { $0.spoken == "Updates aren't set up in this build." })
        #expect(elements.first { $0.label == "Check Now" }?.isEnabled == false)
        #expect(elements.first { $0.role == NSAccessibility.Role.checkBox.rawValue }?.isEnabled == false)
    }

    @Test func eachLinkOpensItsOwnPage() async throws {
        let opened = OpenedLinks()
        let updates = UpdatesModel(updater: updater, isConfigured: true, appVersion: "1.7.0")
        let page = HostedView(
            AboutPane().environment(updates)
                .environment(
                    \.openURL,
                    OpenURLAction { url in
                        opened.urls.append(url.absoluteString)
                        return .handled
                    }),
            width: 686)
        for (button, url) in [
            ("Open What's New", "https://github.com/kevalgangani/gauge/releases"),
            ("Open GitHub", "https://github.com/kevalgangani/gauge"),
            (
                "Report a wrong word or translation",
                "https://github.com/kevalgangani/gauge/issues/new?template=translation.yml"
            ),
        ] {
            try #require(try await page.element(button)).press { opened.urls.last == url }
            #expect(opened.urls.last == url)
        }
        #expect(opened.urls.count == 3)
    }
}

@MainActor
private final class OpenedLinks {
    var urls: [String] = []
}
