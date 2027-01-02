import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins Clipboard's Settings pages: which rows they have, what they say, and what they ask before something is lost.
@MainActor
@Suite(.showsNothing, .survivesRunLoopStops, .serialized, .timeLimit(.minutes(4))) struct ClipboardSettingsViewTests {
    typealias Pages = SettingsPages

    /// The labels of the rows by tab, as the design lists them.
    private nonisolated static let rows = [
        "general": [
            "Open at the edge of the screen", "Show in menu bar", "Paste into the app you're using",
            "Always paste as plain text", "Between several items, put", "Play a sound when something is copied",
            "Keep items for", "Use at most", "Search text in images", "Clear history", "Paste from Other Apps",
        ],
        "links": ["Show previews of links", "Remove tracking from links"],
        "collections": ["No collections", "New Collection…"],
        "privacy": [
            "Skip passwords and private items", "Save what is copied on other devices",
            "Your other Apple devices can share their clipboard with this Mac.",
            "Text that looks like a password, key or card number",
            "Hide history from screen sharing and screenshots", "Never save what is copied from these apps",
            "Passwords", "Keychain Access", "1Password", "Add Apps", "Never save text with these words", "Add",
        ],
    ]

    @Test(arguments: ["general", "links", "collections", "privacy"])
    func everyRowOfTheTableIsThere(tab: String) async throws {
        try await Pages.run { pages in
            #expect(pages.tool.tabs.map(\.id) == ["general", "links", "collections", "privacy"])
            #expect(
                pages.tool.tabs.map { String(localized: $0.title) } == ["General", "Links", "Collections", "Privacy"])
            #expect(
                pages.tool.shortcuts.map { String(localized: $0.title) } == ["Show History", "Paste Next from Queue"])
            let page = try pages.open(tab)
            for row in try #require(Self.rows[tab]) { #expect(try await page.says(row), "\(row)") }
        }
    }

    /// Each switch and each menu changes the setting it names, and no other.
    @Test func everyRowChangesItsOwnSetting() async throws {
        try await Pages.run { pages in
            let settings = pages.settings
            let general = try pages.open("general")
            let privacy = try pages.open("privacy")
            let switches: [Switch] = [
                Switch(page: general, name: "Open at the edge of the screen", setting: \.opensAtEdge),
                Switch(page: general, name: "Show in menu bar", setting: \.showsInMenuBar),
                Switch(page: general, name: "Paste into the app you're using", setting: \.pastes),
                Switch(page: general, name: "Always paste as plain text", setting: \.plainText),
                Switch(page: general, name: "Play a sound when something is copied", setting: \.playsSound),
                Switch(page: general, name: "Search text in images", setting: \.readsImages),
                Switch(page: privacy, name: "Skip passwords and private items", setting: \.skipsPrivate),
                Switch(page: privacy, name: "Save what is copied on other devices", setting: \.savesOtherDevices),
                Switch(
                    page: privacy, name: "Hide history from screen sharing and screenshots",
                    setting: \.hidesFromCapture),
            ]
            for row in switches {
                let (name, setting) = (row.name, row.setting)
                let others = switches.map(\.setting).filter { $0 != setting }
                let otherValues = others.map { settings[keyPath: $0] }
                let before = settings[keyPath: setting]
                let control = try await row.page.control(.checkBox, name)
                #expect(control.text == (before ? "1" : "0"), "\(name)")
                control.press { settings[keyPath: setting] != before }
                #expect(settings[keyPath: setting] != before, "\(name)")
                #expect(others.map { settings[keyPath: $0] } == otherValues, "\(name)")
            }
            try await general.control(.popUpButton, "Between several items, put").choose("A comma") {
                settings.separator == .comma
            }
            #expect(settings.separator == .comma)
            try await privacy.control(.popUpButton, "Text that looks like").choose("Don't save") {
                settings.secrets == .skip
            }
            #expect(settings.secrets == .skip)
        }
    }

    // MARK: Links

    @Test func turningPreviewsOnAsksFirst() async throws {
        try await Pages.run { pages in
            let page = try pages.open("links")
            let question = try page.window.hiddenSheet(
                openedBy: try await page.control(.checkBox, "Show previews of links"))
            #expect(!pages.settings.linkPreviews)
            await answer(question, "Cancel", on: page)
            #expect(!pages.settings.linkPreviews)
        }
    }

    @Test func turningPreviewsOffDeletesThem() async throws {
        try await PreviewHarness.run { harness in
            let links = LinkPreviews(store: harness.store, settings: harness.settings, loader: harness.loader)
            links.apply()
            harness.put("/a", at: "/a", picture: "/a.png")
            let clip = try await harness.copy("/a")
            links.load(clip)
            #expect(try await eventually { try await harness.preview(clip)?.state == .ready })
            let tool = Clipboard(settings: harness.settings, readText: { _ in nil })
            let page = HostedView(form: try #require(tool.tabs.first { $0.id == "links" }).content)
            page.window.setFrameOrigin(CGPoint(x: -6_000, y: 200))
            ActiveApp.show(page.window)
            defer { page.window.close() }
            try await page.control(.checkBox, "Show previews of links").press { !harness.settings.linkPreviews }
            #expect(page.window.attachedSheet == nil)
            #expect(try await eventually { try await harness.preview(clip) == nil })
            #expect(try harness.stored.files("Previews").isEmpty)
            await links.flush()
        }
    }

    // MARK: The history

    @Test func clearHistoryAsksAndSaysWhatStays() async throws {
        try await Pages.run { pages in
            let store = pages.harness.store
            try await store.save("loose")
            let pinned = try await store.save("pinned")
            try await pages.store.setPinned(true, [pinned.id])
            let kept = try await store.save("kept")
            _ = try await pages.store.addCollection("Work", .blue, with: [kept.id])
            let page = try pages.open("general")
            #expect(try await page.says("1 item, "))
            #expect(try await page.says("Pinned or in collections: 2 items, "))
            let button = try await page.control(.button, "Clear History…")
            let question = try page.window.hiddenSheet(openedBy: button)
            let texts = AccessibilityElement(of: question).all.map(\.text)
            #expect(texts.contains("Clear history?"))
            #expect(
                texts.contains(
                    "This deletes all items except pinned ones and those in collections. You can't undo this."))
            await answer(question, "Cancel", on: page)
            #expect(try await pages.harness.list().count == 3)
            await answer(try page.window.hiddenSheet(openedBy: button), "Clear History", on: page)
            #expect(try await page.stopsSaying("1 item, "))
            #expect(try await page.says("Pinned or in collections: 2 items, "))
            #expect(try await pages.harness.list() == ["kept", "pinned"])
        }
    }

    /// The limit doesn't count what is kept for good, so its size is beside it.
    @Test func theSizeIsWhatTheLimitCounts() async throws {
        try await Pages.run { pages in
            let store = pages.harness.store
            try await store.save("loose")
            let pinned = try await store.save("pinned")
            try await pages.store.setPinned(true, [pinned.id])
            try store.database().execute(
                "UPDATE clips SET byteCount = CASE isPinned WHEN 1 THEN 600000000 ELSE 100000000 END")
            let page = try pages.open("general")
            #expect(try await page.says("1 item, 100 MB"))
            #expect(try await page.says("Pinned or in collections: 1 item, 600 MB"))
            try await pages.store.setPinned(false, [pinned.id])
            #expect(try await page.stopsSaying("Pinned or in collections"))
        }
    }

    /// It was moved aside, and the current one may be empty or not made yet.
    @Test(arguments: [true, false]) func theHistoryOfANewerGaugeCanBeCleared(isOn: Bool) async throws {
        try await Pages.run(isOn: isOn) { pages in
            let folder = pages.harness.store.directory.appending(path: ClipStore.unsupportedFolderName)
            if !isOn {
                await pages.store.close()
                for name in try pages.harness.store.files("") {
                    try FileManager.default.removeItem(at: pages.harness.store.directory.appending(path: name))
                }
            }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let page = try pages.open("general")
            #expect(try await page.says("There is also a history from a newer version of Gauge than this one."))
            let button = try await page.control(.button, "Clear History…")
            #expect(button.isEnabled)
            let question = try page.window.hiddenSheet(openedBy: button)
            #expect(
                AccessibilityElement(of: question).all.contains {
                    $0.text.contains("It also deletes the whole history from a newer version of Gauge than this one.")
                })
            await answer(question, "Clear History", on: page)
            #expect(try await page.stopsSaying("from a newer version of Gauge"))
            #expect(!FileManager.default.fileExists(atPath: folder.path))
        }
    }

    /// Each reason has its own words, and they stay until a clearing works.
    @Test func aFailedClearingIsSaidOnThePage() async throws {
        try await Pages.run { pages in
            try await pages.harness.store.save("a")
            let page = try pages.open("general")
            for failure in [ClearingFailure.noRoom, .other] {
                pages.harness.recorder.failedClearing = failure
                let notice = ClipboardNotice.notCleared(failure)
                let detail = String(localized: try #require(notice.detail))
                // On two lines, as languages end a sentence with marks of their own.
                #expect(try await page.says("\(String(localized: notice.title))\n\(detail)"))
            }
            let button = try await page.control(.button, "Clear History…")
            await answer(try page.window.hiddenSheet(openedBy: button), "Clear History", on: page)
            #expect(try await page.stopsSaying(String(localized: ClipboardNotice.notCleared(.other).title)))
        }
    }

    /// Nothing else on the page can be used, and the history isn't left open.
    @Test func turnedOffItSaysWhatIsKeptAndCanClearIt() async throws {
        try await Pages.run(isOn: false) { pages in
            try await pages.harness.store.save("a")
            await pages.store.close()
            let page = try pages.open("general")
            #expect(try await page.says("1 item, "))
            #expect(try await page.says("what was saved before is kept"))
            #expect(try await eventually { await !pages.store.isOpen })
            #expect(try await !page.control(.checkBox, "Always paste as plain text").isEnabled)
            let button = try await page.control(.button, "Clear History…")
            #expect(button.isEnabled)
            await answer(try page.window.hiddenSheet(openedBy: button), "Clear History", on: page)
            #expect(try await page.stopsSaying("what was saved before is kept"))
            #expect(try await eventually { await !pages.store.isOpen })
            try await pages.store.open()
            #expect(try await pages.harness.list().isEmpty)
        }
    }

    /// Looking at the page makes no history where there was none.
    @Test func turnedOffAndNeverUsedItMakesNoFile() async throws {
        try await Pages.run(isOn: false) { pages in
            await pages.store.close()
            try FileManager.default.removeItem(at: pages.harness.store.directory)
            for tab in ["general", "collections"] {
                let page = try pages.open(tab)
                _ = try await page.elements()
                try await Task.sleep(for: .milliseconds(100))
                #expect(try await !page.texts().contains { $0.contains("what was saved before is kept") })
            }
            #expect(!FileManager.default.fileExists(atPath: pages.harness.store.directory.path))
        }
    }

    @Test func aShorterTimeCleansAtOnce() async throws {
        try await Pages.run { pages in
            let store = pages.harness.store
            try await store.save("old")
            let pinned = try await store.save("old and pinned")
            try await pages.store.setPinned(true, [pinned.id])
            store.wait(3 * 86_400)
            try await store.save("new")
            let page = try pages.open("general")
            #expect(try await page.says("Pinned items and collections stay until you delete them."))
            try await page.control(.popUpButton, "Keep items for").choose("1 day") { pages.settings.keepsFor == .day }
            #expect(page.window.attachedSheet == nil)
            #expect(try await eventually { try await pages.harness.list() == ["new", "old and pinned"] })
        }
    }

    @Test func aSmallerLimitCleansAtOnce() async throws {
        try await Pages.run { pages in
            pages.settings.sizeLimit = .gb1
            for byte in UInt8(1)...4 {
                pages.harness.store.wait(1)
                _ = try await pages.store.save(StoreHarness.picture(byte, count: 1_000))
            }
            // As large as it says, without writing that much.
            try pages.harness.store.database().execute("UPDATE clips SET byteCount = 100000000")
            let page = try pages.open("general")
            try await page.control(.popUpButton, "Use at most").choose("250 MB") { pages.settings.sizeLimit == .mb250 }
            #expect(try await eventually { try await pages.harness.list().count == 2 })
        }
    }
}

private struct Switch {
    let page: HostedView
    let name: String
    let setting: ReferenceWritableKeyPath<ClipboardSettings, Bool>
}
