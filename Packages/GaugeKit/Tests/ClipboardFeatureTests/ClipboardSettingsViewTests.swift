import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins Clipboard's Settings pages: which rows they have, what they say, and what they ask before something is lost.
@MainActor
@Suite(.survivesRunLoopStops, .serialized, .timeLimit(.minutes(4))) struct ClipboardSettingsViewTests {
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
            "Passwords and private items", "Text that looks like a password, key or card number",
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
                Switch(page: privacy, name: "Passwords and private items", setting: \.skipsPrivate),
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
            #expect(try await page.says("3 items, "))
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
            #expect(try await page.says("2 items, "))
            #expect(try await pages.harness.list() == ["kept", "pinned"])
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
                #expect(try await page.says(String(localized: notice.title)))
                #expect(try await page.says(String(localized: try #require(notice.detail))))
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

    // MARK: Opening and permissions

    @Test func theEdgeRowSaysWhyItIsOff() async throws {
        try await Pages.run(dock: EdgeDesktop.Dock(autohides: true)) { pages in
            pages.settings.opensAtEdge = true
            let page = try pages.open("general")
            #expect(try await page.says("the Dock comes out there"))
            let row = try await page.control(.checkBox, "Open at the edge of the screen")
            #expect(!row.isEnabled && row.text == "0")
            // Nobody told of this; the page asks when it appears.
            #expect(pages.settings.opensAtEdge)
            pages.edge.dock = EdgeDesktop.Dock()
            let again = try pages.open("general")
            #expect(try await again.says("A full Dock leaves little of it free."))
            let free = try await again.control(.checkBox, "Open at the edge of the screen")
            #expect(free.isEnabled && free.text == "1")
            free.press { !pages.settings.opensAtEdge }
            #expect(!pages.settings.opensAtEdge)
        }
    }

    @Test func theShortcutRowSaysWhatItTakes() throws {
        let tool = Clipboard(settings: ClipboardSettings(defaults: TestDefaults().defaults), readText: { _ in nil })
        let detail = String(localized: try #require(tool.shortcuts.first?.detail))
        #expect(detail.contains("instead of what the app does with these keys"))
        #expect(detail.contains("⇧⌘V is often Paste and Match Style"))
    }

    /// Opening the page asks for nothing.
    @Test(arguments: [PasteboardAccess.denied, .asks]) func aMissingPermissionSaysWhatDoesNotWork(
        access: PasteboardAccess
    ) async throws {
        try await Pages.run(access: access) { pages in
            pages.harness.mac.hasAccessibility = false
            let page = try pages.open("general")
            #expect(try await page.says("Not saving yet. Gauge needs this to read what you copy."))
            #expect(try await page.says("Needed to paste for you. Without it, items are only copied."))
            #expect(pages.harness.mac.questions == 0)
            #expect(pages.accessibilityOpened == 0 && pages.harness.mac.settingsOpened == 0)
            let buttons = try await page.elements().filter { $0.isButton && $0.label.hasPrefix("Open System Settings") }
            try #require(buttons.count == 2)
            buttons[0].press { pages.harness.mac.settingsOpened == 1 }
            #expect(pages.accessibilityOpened == 0)
            buttons[1].press { pages.accessibilityOpened == 1 }
            #expect(pages.harness.mac.settingsOpened == 1 && pages.accessibilityOpened == 1)
            // It is noticed by itself.
            pages.harness.mac.access = .allowed
            pages.harness.mac.hasAccessibility = true
            #expect(try await page.stopsSaying("Not saving yet"))
            #expect(try await page.stopsSaying("Without it"))
            #expect(try await page.says("Allowed"))
        }
    }

    /// macOS hasn't asked yet, and the sheet says what comes before it does.
    @Test func beforeMacOSAskedTheButtonOpensTheSheet() async throws {
        try await Pages.run(access: .notAsked) { pages in
            let page = try pages.open("general")
            try await page.control(.button, "Continue").press { pages.tool.isSettingUp }
            #expect(pages.tool.isSettingUp && pages.harness.mac.questions == 0)
            #expect(pages.harness.mac.settingsOpened == 0)
        }
    }
}

private struct Switch {
    let page: HostedView
    let name: String
    let setting: ReferenceWritableKeyPath<ClipboardSettings, Bool>
}
