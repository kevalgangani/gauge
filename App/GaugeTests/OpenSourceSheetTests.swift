import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import Gauge

/// Pins the list of open-source packages over About, as VoiceOver finds it, and what its controls do.
@Suite(.showsNothing, .serialized) @MainActor struct OpenSourceSheetTests {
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

    /// SwiftUI's own sheets keep their size. Dragged far in, this one stops while Done is still in view.
    @Test func aboutOpensItAndItsCornerCanBeDragged() async throws {
        let updates = UpdatesModel(updater: FakeUpdater(), isConfigured: true, appVersion: "1.7.0")
        let page = HostedView(AboutPane().environment(updates), width: 686)
        let sheet = try await page.sheet(openedWith: "Show Open-Source Packages")
        let opened = sheet.frame.size
        await dragCorner(of: sheet, by: CGSize(width: 150, height: -100))
        #expect(sheet.frame.width > opened.width && sheet.frame.height > opened.height)
        await dragCorner(of: sheet, by: CGSize(width: -700, height: 600))
        #expect(sheet.frame.width == 560)
        #expect((361..<opened.height).contains(sheet.frame.height))
        let done = try #require(AccessibilityElement(of: sheet).all.first { $0.isButton && $0.label == "Done" })
        #expect(sheet.frame.contains(done.frame))
        done.press { page.window.attachedSheet == nil }
        #expect(page.window.attachedSheet == nil)
    }
    /// Drags the lower right corner of `window` as the user does.
    ///
    /// A sheet grows to both sides, so the mouse's place in it changes meanwhile. Each is worked out when its
    /// turn comes, unlike in `Mouse.drag`, whose last one would undo the width.
    private func dragCorner(of window: NSWindow, by delta: CGSize) async {
        let start = CGPoint(x: window.frame.maxX - 2, y: window.frame.minY + 2)
        let event: @MainActor @Sendable (NSEvent.EventType, CGFloat) -> NSEvent? = { type, share in
            let mouse = CGPoint(x: start.x + delta.width * share, y: start.y + delta.height * share)
            return NSEvent.mouseEvent(
                with: type, location: window.convertPoint(fromScreen: mouse), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)
        }
        let (steps, pressed) = (5, event(.leftMouseDown, 0))
        var step = 0
        let timer = Timer(timeInterval: 0.03, repeats: true) { timer in
            let isOver = MainActor.assumeIsolated {
                step += 1
                let next =
                    step > steps ? event(.leftMouseUp, 1) : event(.leftMouseDragged, CGFloat(step) / CGFloat(steps))
                if let next { NSApp.postEvent(next, atStart: false) }
                return step > steps
            }
            if isOver { timer.invalidate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        var isLetGo = false
        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didEndLiveResizeNotification, object: window, queue: nil
        ) { _ in MainActor.assumeIsolated { isLetGo = true } }
        defer { NotificationCenter.default.removeObserver(observer) }
        inOwnRunLoop { if let pressed { window.sendEvent(pressed) } }
        #expect(await waitUntil { isLetGo })
    }
}
