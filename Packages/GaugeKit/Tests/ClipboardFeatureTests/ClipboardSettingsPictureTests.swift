import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Draws Clipboard's Settings pages in all their states, to look at beside the mockup. Does nothing unless
/// GAUGE_RENDER_DIR names a folder for the pictures.
@MainActor
@Suite(.enabled(if: ViewRenderer.writes), .survivesRunLoopStops, .serialized) struct ClipboardSettingsPictureTests {
    /// Draws the `tab`, as wide as in Settings and as high as all its rows.
    private func draw(_ tab: String, _ pages: SettingsPages, named name: String, height: CGFloat) async throws {
        for isDark in [false, true] {
            let content = try #require(pages.tool.tabs.first { $0.id == tab }).content
            let size = CGSize(width: 686, height: height)
            let host = NSHostingView(rootView: Form { content }.formStyle(.grouped))
            let window = NSWindow(
                contentRect: CGRect(origin: CGPoint(x: -6_000, y: 200), size: size), styleMask: [.borderless],
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.setContentSize(size)
            defer { window.close() }
            try await WindowRenderer.write(window, named: "settings-\(name)", isDark: isDark)
        }
    }

    /// What the buttons are called in the language the pictures are drawn in.
    private static func text(_ resource: LocalizedStringResource) -> String { String(localized: resource) }
    private static func deleting(_ name: String) -> String {
        text(LocalizedStringResource("Delete \(name)", bundle: .clipboardFeature))
    }

    private func fill(_ pages: SettingsPages) async throws {
        for index in 1...36 { try await pages.harness.store.save("Made-up text \(index)") }
        let kept = try await pages.harness.store.save("An address")
        let other = try await pages.harness.store.save("An answer")
        _ = try await pages.store.addCollection("Work", .blue, with: [kept.id, other.id])
        _ = try await pages.store.addCollection("Recipes", .orange)
        _ = try await pages.store.addCollection("Ideas for the trip in the summer, and all there is to pack", .pink)
        pages.settings.skippedApps.append("com.example.Notebook")
        pages.settings.skippedWords = ["Project Lighthouse", "salary"]
        // Those in the collection are older than a month.
        try pages.harness.store.database().execute(
            """
            UPDATE clips SET byteCount = 630000;
            UPDATE clips SET date = date - 5000000 WHERE collection IS NOT NULL
            """)
    }

    @Test(arguments: [true, false]) func allTabs(isOn: Bool) async throws {
        try await SettingsPages.run(isOn: isOn) { pages in
            let state = isOn ? "" : "-off"
            try await draw("collections", pages, named: "collections-none" + state, height: 220)
            try await fill(pages)
            try await draw("general", pages, named: "general" + state, height: 910)
            try await draw("links", pages, named: "links" + state, height: 200)
            try await draw("collections", pages, named: "collections" + state, height: 320)
            try await draw("privacy", pages, named: "privacy" + state, height: 730)
        }
    }

    @Test(arguments: [PasteboardAccess.denied, .notAsked])
    func withoutPermissions(access: PasteboardAccess) async throws {
        try await SettingsPages.run(access: access, dock: EdgeDesktop.Dock(autohides: true)) { pages in
            pages.harness.mac.hasAccessibility = false
            pages.settings.opensAtEdge = true
            try await fill(pages)
            try await draw(
                "general", pages, named: access == .denied ? "general-not-allowed" : "general-not-asked", height: 860)
        }
    }

    @Test func pausedBeforeMacOSAsked() async throws {
        try await SettingsPages.run(access: .notAsked) { pages in
            pages.harness.recorder.isPaused = true
            try await fill(pages)
            try await draw("general", pages, named: "general-not-asked-paused", height: 860)
        }
    }

    @Test(arguments: [true, false]) func aFailedClearing(isOn: Bool) async throws {
        try await SettingsPages.run(isOn: isOn) { pages in
            try await fill(pages)
            pages.harness.recorder.failedClearing = isOn ? .noRoom : .other
            try await draw(
                "general", pages, named: isOn ? "general-not-cleared" : "general-not-cleared-off", height: 880)
        }
    }

    @Test func aHistoryOfANewerGauge() async throws {
        try await SettingsPages.run { pages in
            try await fill(pages)
            try FileManager.default.createDirectory(
                at: pages.harness.store.directory.appending(path: ClipStore.unsupportedFolderName),
                withIntermediateDirectories: true)
            try await draw("general", pages, named: "general-newer", height: 890)
        }
    }

    /// The dialog draws itself, as there is no picture of a sheet.
    @Test func dialogs() async throws {
        try await SettingsPages.run { pages in
            try await fill(pages)
            let summary = try #require(pages.tool.summary)
            let following = Task { await summary.follow() }
            defer { following.cancel() }
            #expect(await waitUntil { summary.contents != nil })
            try await WindowRenderer.write(
                CollectionForm(subject: .new, summary: summary), named: "settings-collection-new", width: 400)
            let collection = try #require(summary.contents?.collections.first?.collection)
            try await WindowRenderer.write(
                CollectionForm(subject: .renamed(collection), summary: summary), named: "settings-collection-rename",
                width: 400)
            let taken = ClipCollection(id: collection.id, name: "recipes", color: .mint)
            try await WindowRenderer.write(
                CollectionForm(subject: .renamed(taken), summary: summary), named: "settings-collection-taken",
                width: 400)
            let gone = ClipCollection(id: 99, name: "Travel", color: .mint)
            try await WindowRenderer.write(
                CollectionForm(subject: .renamed(gone), summary: summary), named: "settings-collection-gone", width: 400
            )
        }
    }

    @Test func questions() async throws {
        try await SettingsPages.run { pages in
            try await fill(pages)
            for isDark in [false, true] {
                pages.settings.keepsFor = isDark ? .forever : .month
                let clearing = Self.text(LocalizedStringResource("Clear History…", bundle: .clipboardFeature))
                try await drawQuestion(openedBy: clearing, on: "general", of: pages, isDark: isDark)
                try await drawQuestion(openedBy: Self.deleting("Work"), on: "collections", of: pages, isDark: isDark)
            }
        }
    }

    /// An old item comes into the collection while its question is open.
    @Test func aQuestionThatChanges() async throws {
        try await SettingsPages.run { pages in
            try await fill(pages)
            let recipes = try #require(try await pages.store.collections().first { $0.name == "Recipes" })
            let old = try await pages.harness.store.save("old").id
            try await pages.store.setPinned(true, [old])
            try pages.harness.store.database().execute("UPDATE clips SET date = date - 5000000 WHERE id = \(old)")
            let button = Self.deleting("Recipes")
            for isDark in [false, true] {
                try await drawQuestion(openedBy: button, on: "collections", of: pages, isDark: isDark) {
                    try await pages.store.move([old], toCollection: recipes.id)
                    try await pages.store.setPinned(false, [old])
                }
                try await pages.store.setPinned(true, [old])
            }
        }
    }

    /// The question in each of its states, one above the other: nothing may move.
    @Test func questionStates() throws {
        for isDark in [false, true] {
            let question = CollectionAlert(
                name: "Recipes", consequence: KeepTime.month.consequence(limit: .mb500), lost: .counting)
            let window = question.alert.window
            window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            let states = [LostItems.counting, .counted(0), .counted(1), .counted(2_345), .unknown]
            let size = window.frame.size
            let page = NSView(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height * 5))
            let sheet = try #require(ViewRenderer.image(of: page))
            for (index, state) in states.enumerated() {
                question.show(state)
                let picture = try #require(window.contentView.flatMap { ViewRenderer.image(of: $0) })
                picture.place(on: sheet, at: CGFloat(states.count - 1 - index) * size.height, isDark: isDark)
            }
            try ViewRenderer.save(sheet, named: "settings-delete-question-states", isDark: isDark)
        }
    }

    /// The question with a history of a newer Gauge, which has the most to say.
    @Test func theQuestionWithANewerHistory() async throws {
        try await SettingsPages.run { pages in
            try await fill(pages)
            try FileManager.default.createDirectory(
                at: pages.harness.store.directory.appending(path: ClipStore.unsupportedFolderName),
                withIntermediateDirectories: true)
            let clearing = Self.text(LocalizedStringResource("Clear History…", bundle: .clipboardFeature))
            for isDark in [false, true] {
                try await drawQuestion(openedBy: clearing, on: "general", of: pages, isDark: isDark, suffix: "-newer")
            }
        }
    }

    private func drawQuestion(
        openedBy button: String, on tab: String, of pages: SettingsPages, isDark: Bool, suffix: String = "",
        then change: (() async throws -> Void)? = nil
    ) async throws {
        let content = try #require(pages.tool.tabs.first { $0.id == tab }).content
        let isGeneral = tab == "general"
        let name =
            (isGeneral ? "settings-clear-question" : "settings-delete-question") + (change == nil ? suffix : "-changed")
        let page = HostedView(
            Form { content }.formStyle(.grouped).frame(height: isGeneral ? 860 : 320), width: 686, isDark: isDark)
        let window = page.window
        defer { window.close() }
        window.setFrameOrigin(CGPoint(x: -6_000, y: 200))
        // The first picture makes the window look active.
        try await WindowRenderer.write(window, named: name, isDark: isDark)
        #expect(try await page.says(isGeneral ? "36 items" : "2 items"))
        let control = try await page.control(.button, button)
        let question = try await window.laterSheet(openedBy: control)
        try await change?()
        try await Task.sleep(for: .seconds(1))
        // macOS moved it onto the screen. A transparent window has no picture, so it has to leave that first.
        window.setFrameOrigin(CGPoint(x: -6_000, y: 200))
        try #require(!NSScreen.screens.contains { $0.frame.intersects(window.frame) })
        window.alphaValue = 1
        try await Task.sleep(for: .milliseconds(300))
        let picture = try #require(WindowRenderer.image(of: window))
        let dialog = try #require(question.contentView.flatMap { ViewRenderer.image(of: $0) })
        try ViewRenderer.save(dialog.laid(on: picture, isDark: isDark), named: name, isDark: isDark)
        window.alphaValue = 0
        let cancel = Self.text(LocalizedStringResource("Cancel", bundle: .clipboardFeature))
        await answer(question, cancel, on: page)
    }
}
