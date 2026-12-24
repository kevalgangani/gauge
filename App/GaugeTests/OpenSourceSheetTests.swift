import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import Gauge

/// Pins the list of open-source packages over About, as VoiceOver finds it, and what its controls do.
@Suite(.serialized) @MainActor struct OpenSourceSheetTests {
    @Test func everyPackageIsThereWithItsPurposeAndLicences() async throws {
        let elements = try await HostedView(OpenSourceSheet(), width: 560).elements()
        let spoken = elements.map(\.spoken)
        #expect(spoken.contains("Open-source packages"))
        for package in OpenSourcePackage.all {
            #expect(spoken.contains { $0.contains(package.name) }, "\(package.name)")
            #expect(spoken.contains { $0.contains(String(localized: package.purpose)) }, "\(package.name)")
            #expect(elements.contains { $0.isButton && $0.label == "Open the page of \(package.name)" })
        }
        #expect(spoken.contains { $0.contains("MIT, BSD, zlib") })
        // The texts come when they are asked for.
        #expect(!spoken.contains { $0.contains("Permission is hereby granted") })
    }

    @Test func eachPageIsOpenedByItsOwnButton() async throws {
        var opened: [URL] = []
        let sheet = HostedView(
            OpenSourceSheet().environment(
                \.openURL,
                OpenURLAction { url in
                    opened.append(url)
                    return .handled
                }), width: 560)
        for package in OpenSourcePackage.all {
            try #require(try await sheet.element("Open the page of \(package.name)")).press {
                opened.last == package.page
            }
        }
        #expect(opened == OpenSourcePackage.all.compactMap(\.page))
    }

    @Test(arguments: OpenSourcePackage.all.map(\.id)) func aLicenceIsShownWholeAndHiddenAgain(id: String) async throws {
        let package = try #require(OpenSourcePackage.all.first { $0.id == id })
        let sheet = HostedView(OpenSourceSheet(), width: 560)
        let isThere = { (found: [AccessibilityElement]) in
            found.contains { !package.licenceText.isEmpty && $0.text == package.licenceText }
        }
        try #require(try await sheet.element("Show the licence of \(package.name)")).press()
        let shown = try await sheet.elements(until: isThere)
        #expect(isThere(shown))
        try #require(shown.first { $0.label == "Hide the licence of \(package.name)" }).press()
        #expect(try await !isThere(sheet.elements { !isThere($0) }))
    }

    @Test func aboutOpensItAndItCanBeMadeLarger() async throws {
        let updates = UpdatesModel(updater: FakeUpdater(), isConfigured: true, appVersion: "1.7.0")
        let page = HostedView(AboutPane().environment(updates), width: 686)
        // On no screen, and so the sheet neither.
        page.window.setFrameOrigin(CGPoint(x: -6000, y: 200))
        page.window.orderFrontRegardless()
        try #require(try await page.element("Show Open-Source Packages")).press { page.window.attachedSheet != nil }
        let sheet = try #require(page.window.attachedSheet)
        #expect(sheet.styleMask.contains(.resizable))
        sheet.setContentSize(CGSize(width: 800, height: 900))
        // Its content, and the bar with Done below it.
        #expect(await waitUntil { sheet.contentMinSize.width == 560 && sheet.contentMinSize.height > 360 })
        #expect(sheet.frame.width == 800)
        let done = try #require(AccessibilityElement(of: sheet).all.first { $0.isButton && $0.label == "Done" })
        done.press { page.window.attachedSheet == nil }
        #expect(page.window.attachedSheet == nil)
    }
}
