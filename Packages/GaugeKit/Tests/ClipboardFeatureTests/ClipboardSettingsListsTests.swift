import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins the lists on Clipboard's Settings pages: the collections, and the apps and words that are never saved.
@MainActor
@Suite(.showsNothing, .survivesRunLoopStops, .serialized, .timeLimit(.minutes(4))) struct ClipboardSettingsListsTests {
    private typealias Pages = SettingsPages

    /// Presses "Rename…" or "New Collection…", and gives the form that opens.
    private func form(_ button: String, on page: HostedView) async throws -> NSWindow {
        try page.window.hiddenSheet(openedBy: try await page.control(.button, button))
    }

    private func button(_ name: String, in window: NSWindow) throws -> AccessibilityElement {
        try #require(AccessibilityElement(of: window).first(.button, label: name), "\(name)")
    }

    /// The system's pop-up button with the colors.
    private func color(in window: NSWindow) throws -> AccessibilityElement {
        try #require(AccessibilityElement(of: window).first(.popUpButton))
    }

    private func says(_ text: String, in window: NSWindow) -> Bool {
        AccessibilityElement(of: window).all.contains { $0.spoken.contains(text) }
    }

    // MARK: Collections

    @Test func collectionsAreMade() async throws {
        try await Pages.run { pages in
            _ = try await pages.store.addCollection("Travel", .red)
            let page = try pages.open("collections")
            #expect(try await page.says("Travel"))
            let form = try await form("New Collection…", on: page)
            // Nobody did anything wrong yet.
            #expect(says("New Collection", in: form) && !says("A collection needs a name.", in: form))
            #expect(try !button("Create", in: form).isEnabled)
            // The first color that none has.
            #expect(try color(in: form).text == "Orange")
            try await page.type(" ", into: "Name", of: form)
            #expect(await waitUntil { says("A collection needs a name.", in: form) })
            for taken in ["travel", "History", "pinned"] {
                try await page.type(taken, into: "Name", of: form)
                #expect(await waitUntil { says("That name is already used.", in: form) }, "\(taken)")
                #expect(try !button("Create", in: form).isEnabled)
            }
            try await page.type(" Work ", into: "Name", of: form)
            try color(in: form).choose("Mint") { (try? color(in: form).text) == "Mint" }
            #expect(await waitUntil { (try? button("Create", in: form).isEnabled) == true })
            await answer(form, "Create", on: page)
            #expect(try await page.says("Work"))
            let made = try await pages.store.collections()
            #expect(made.map(\.name) == ["Travel", "Work"] && made.map(\.color) == [.red, .mint])
        }
    }

    @Test func collectionsAreRenamed() async throws {
        try await Pages.run { pages in
            _ = try await pages.store.addCollection("Travel", .red)
            _ = try await pages.store.addCollection("Work", .blue)
            let page = try pages.open("collections")
            let form = try await form("Rename Travel", on: page)
            #expect(says("Rename Collection", in: form))
            #expect(try color(in: form).text == "Red")
            // It may keep its own name, in another case too.
            try await page.type("TRAVEL", into: "Name", of: form)
            #expect(try button("Rename", in: form).isEnabled)
            try await page.type("work", into: "Name", of: form)
            #expect(await waitUntil { (try? button("Rename", in: form).isEnabled) == false })
            try await page.type("Trips", into: "Name", of: form)
            #expect(await waitUntil { (try? button("Rename", in: form).isEnabled) == true })
            await answer(form, "Rename", on: page)
            #expect(try await page.says("Trips"))
            let now = try await pages.store.collections()
            #expect(now.map(\.name) == ["Trips", "Work"] && now.map(\.color) == [.red, .blue])
        }
    }

    @Test func deletingACollectionSaysWhatHappensToItsItems() async throws {
        try await Pages.run { pages in
            let clip = try await pages.harness.store.save("kept")
            _ = try await pages.store.addCollection("Work", .blue, with: [clip.id])
            let page = try pages.open("collections")
            #expect(try await page.says("1 item"))
            let delete = try await page.control(.button, "Delete Work")
            let question = try await page.window.laterSheet(openedBy: delete)
            #expect(says("Delete “Work”?", in: question))
            #expect(
                says(
                    "Its items stay in History, but are no longer kept for good. Items older than 1 month are deleted, "
                        + "and the oldest ones when the history takes more than 500 MB. Pinned items stay.",
                    in: question))
            #expect(await waitUntil { says("No items will be deleted right away.", in: question) })
            await answer(question, "Cancel", on: page)
            #expect(try await pages.store.collections().count == 1)
            await answer(try await page.window.laterSheet(openedBy: delete), "Delete Collection", on: page)
            #expect(try await page.says("No collections"))
            #expect(try await pages.store.collections().isEmpty)
            #expect(try await pages.harness.list() == ["kept"])
        }
    }

    /// Another place can make one, such as the panel.
    @Test func thePageFollowsTheStore() async throws {
        try await Pages.run { pages in
            let page = try pages.open("collections")
            #expect(try await page.says("No collections"))
            _ = try await pages.store.addCollection("Work", .blue)
            #expect(try await page.says("Work"))
            #expect(try await page.stopsSaying("No collections"))
        }
    }

    // MARK: Never saved

    @Test func appsAreAddedByChoosingThem() async throws {
        try await Pages.run { pages in
            pages.settings.skippedApps = ["com.EXAMPLE.vault", "com.1password.1password"]
            let page = try pages.open("privacy")
            // One that isn't installed has its name too.
            #expect(try await page.says("1Password"))
            let add = try await page.control(.button, "Add Apps")
            add.press()
            #expect(pages.settings.skippedApps.count == 2)
            pages.chosenApps = ["Notebook", "Vault", "Notebook"]
            add.press { pages.settings.skippedApps.count > 2 }
            #expect(
                pages.settings.skippedApps == ["com.EXAMPLE.vault", "com.1password.1password", "com.example.Notebook"])
            #expect(try await page.says("Notebook"))
            try await page.control(.button, "Remove Notebook").press { pages.settings.skippedApps.count == 2 }
            #expect(pages.settings.skippedApps == ["com.EXAMPLE.vault", "com.1password.1password"])
        }
    }

    @Test func wordsAreAddedAndRemoved() async throws {
        try await Pages.run { pages in
            let page = try pages.open("privacy")
            #expect(try await !page.control(.button, "Add Word").isEnabled)
            // Nothing that could be found in a text.
            try await page.type(" \u{AD} ", into: "Word or phrase")
            #expect(try await !page.control(.button, "Add Word").isEnabled)
            for word in [" Project X ", "salary"] {
                try await page.type(word, into: "Word or phrase")
                let add = try await page.control(.button, "Add Word")
                #expect(await waitUntil { add.isEnabled })
                let count = pages.settings.skippedWords.count
                add.press { pages.settings.skippedWords.count > count }
            }
            #expect(pages.settings.skippedWords == ["Project X", "salary"])
            // The field is empty again.
            #expect(try await !page.control(.button, "Add Word").isEnabled)
            try await page.type("SALARY", into: "Word or phrase")
            try await page.control(.button, "Add Word").press()
            #expect(pages.settings.skippedWords == ["Project X", "salary"])
            try await page.control(.button, "Remove Project X").press { pages.settings.skippedWords.count == 1 }
            #expect(pages.settings.skippedWords == ["salary"])
        }
    }

    /// No text may say that every password is found, that no recorder shows the history, or that private items are
    /// never saved, as the switch may be off.
    @Test func thePrivacyPagePromisesNothing() async throws {
        try await Pages.run { pages in
            let page = try pages.open("privacy")
            #expect(try await page.says("Gauge can't recognize every one."))
            #expect(try await page.says("Some apps that record the screen may still show the history."))
            #expect(try await page.says("Leaves out what an app marks as confidential or temporary."))
        }
    }

    @Test(arguments: ["collections", "privacy"]) func offNothingCanBeChanged(tab: String) async throws {
        try await Pages.run(isOn: false) { pages in
            _ = try await pages.store.addCollection("Work", .blue)
            pages.settings.skippedWords = ["draft"]
            let page = try pages.open(tab)
            #expect(try await page.says(tab == "privacy" ? "draft" : "Work"))
            let controls = try await page.elements().filter { $0.isButton || $0.role == "AXCheckBox" }
            #expect(!controls.isEmpty && controls.allSatisfy { !$0.isEnabled })
        }
    }
}
