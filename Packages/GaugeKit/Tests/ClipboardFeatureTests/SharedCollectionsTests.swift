import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that the panel and the Settings page agree on the collections while both are open.
@MainActor
@Suite(.showsNothing, .survivesRunLoopStops, .serialized, .timeLimit(.minutes(2))) struct SharedCollectionsTests {
    /// The page with the collections "Work", which has an item, and "Home", and the open panel showing "Work".
    private func run(
        _ body: @MainActor (SettingsPages, HostedView, PanelModel) async throws -> Void
    ) async throws {
        try await SettingsPages.run { pages in
            let clip = try await pages.harness.store.save("plan")
            try await pages.harness.store.save("other")
            let work = try await pages.store.addCollection("Work", .blue, with: [clip.id])
            _ = try await pages.store.addCollection("Home", .red)
            let page = try pages.open("collections")
            let model = try #require(pages.tool.panel?.model)
            await model.willOpen(from: nil)
            model.filter = .collection(work.id)
            await model.settle()
            try #require(model.clips.map(\.excerpt) == ["plan"])
            try await body(pages, page, model)
            model.didClose()
        }
    }

    private func sheet(_ button: String, on page: HostedView) async throws -> NSWindow {
        try await page.window.laterSheet(openedBy: try await page.control(.button, button))
    }

    private func isOn(_ button: String, in sheet: NSWindow) -> Bool {
        AccessibilityElement(of: sheet).first(.button, label: button)?.isEnabled == true
    }

    /// Renames "Work" in Settings.
    private func rename(to name: String, on page: HostedView) async throws {
        let form = try await sheet("Rename Work", on: page)
        try await page.type(name, into: "Name", of: form)
        #expect(await waitUntil { isOn("Rename", in: form) })
        await answer(form, "Rename", on: page)
    }

    private func delete(on page: HostedView) async throws {
        await answer(try await sheet("Delete Work", on: page), "Delete Collection", on: page)
    }

    // MARK: Changed in Settings

    @Test func thePanelStaysInARenamedCollection() async throws {
        try await run { _, page, model in
            let (filter, selection) = (model.filter, model.selection)
            try await rename(to: "Job", on: page)
            #expect(await waitUntil { model.collections.map(\.name) == ["Job", "Home"] })
            #expect(model.filter == filter && model.selection == selection && model.clips.count == 1)
            #expect(model.clips.first.flatMap(model.collectionName(of:)) == "Job")
        }
    }

    @Test func thePanelLeavesADeletedCollection() async throws {
        try await run { _, page, model in
            let id = try #require(model.collections.first).id
            try await delete(on: page)
            #expect(await waitUntil { model.filter == .all && model.clips.count == 2 })
            #expect(model.clips.allSatisfy { $0.collectionID == nil } && model.problem == nil)
            #expect(!model.actions(for: model.selection).contains(.move(id)))
            // A menu that was open before still offers it.
            await model.perform(.move(id), on: model.selection)
            #expect(model.problem == nil)
        }
    }

    /// Its items are still there, and so is what was typed.
    @Test(arguments: [PanelAction.rename, .edit, .newCollection])
    func aDialogOfThePanelOutlivesTheCollection(_ action: PanelAction) async throws {
        try await run { pages, page, model in
            await model.perform(action)
            let form = try #require(model.form)
            #expect(await waitUntil { action != .edit || form.text != nil })
            if action == .edit { form.text = "typed" } else { form.name = "typed" }
            try await delete(on: page)
            #expect(await waitUntil { model.filter == .all && model.clips.count == 2 })
            #expect(model.form === form && form.canConfirm && form.hint == nil)
            await form.confirm()?.value
            #expect(model.dialog == nil && model.problem == nil)
            let clips = try await pages.store.clips(.all, kind: nil, matching: "", after: nil, limit: 9)?.clips ?? []
            let plan = try #require(clips.last)
            switch action {
            case .edit: #expect(plan.excerpt == "typed")
            case .rename: #expect(plan.name == "typed")
            default:
                let made = try #require(try await pages.store.collections().last)
                #expect(made.name == "typed" && plan.collectionID == made.id)
            }
        }
    }

    /// A name is free or taken by what Settings did just now.
    @Test func theDialogOfThePanelKnowsTheNewNames() async throws {
        try await run { _, page, model in
            await model.perform(.newCollection)
            let form = try #require(model.form)
            form.name = "job"
            #expect(form.canConfirm)
            try await rename(to: "Job", on: page)
            #expect(await waitUntil { form.hint == .nameTaken && !form.canConfirm })
            form.name = "Work"
            #expect(form.canConfirm)
        }
    }

    // MARK: Changed in the panel

    @Test(arguments: ["New Collection…", "Rename Work"])
    func theFormInSettingsKnowsTheNewNames(_ button: String) async throws {
        try await run { _, page, model in
            let confirm = button.hasPrefix("New") ? "Create" : "Rename"
            let sheet = try await sheet(button, on: page)
            try await page.type("Trips", into: "Name", of: sheet)
            #expect(await waitUntil { isOn(confirm, in: sheet) })
            #expect(await model.addCollection("trips", .mint, for: []) == nil)
            #expect(await waitUntil { !isOn(confirm, in: sheet) })
            #expect(
                AccessibilityElement(of: sheet).all.contains { $0.spoken.contains("That name is already used.") })
            await answer(sheet, "Cancel", on: page)
            #expect(try await page.says("trips"))
        }
    }

    /// The item goes into the collection while its question is open. It stays in History.
    @Test func whatIsPutIntoADeletedCollectionStays() async throws {
        try await run { pages, page, model in
            let id = try #require(model.collections.first).id
            let question = try await sheet("Delete Work", on: page)
            model.filter = .all
            await model.settle()
            await model.perform(.move(id), on: model.clips.map(\.id))
            await answer(question, "Delete Collection", on: page)
            #expect(await waitUntil { model.collections.map(\.name) == ["Home"] })
            #expect(try await pages.harness.list() == ["other", "plan"])
            #expect(await waitUntil { model.clips.allSatisfy { $0.collectionID == nil } })
        }
    }

    /// Nothing says that it was renamed when it is gone.
    @Test func whatIsGoneIsNotRenamed() async throws {
        try await run { pages, page, model in
            let id = try #require(model.collections.first).id
            let form = try await sheet("Rename Work", on: page)
            try await page.type("Job", into: "Name", of: form)
            #expect(await waitUntil { isOn("Rename", in: form) })
            try await pages.store.deleteCollection(id)
            await #expect(throws: ClipStoreError.notFound) {
                try await pages.store.renameCollection(id, to: "Job", .blue)
            }
            @MainActor func says(_ text: String) -> Bool {
                AccessibilityElement(of: form).all.contains { $0.spoken.contains(text) }
            }
            #expect(await waitUntil { says("This collection was deleted.") && !isOn("Rename", in: form) })
            // Typing doesn't bring it back.
            try await page.type("Jobs", into: "Name", of: form)
            #expect(says("This collection was deleted.") && !isOn("Rename", in: form) && !says("Try again."))
            await answer(form, "Cancel", on: page)
        }
    }
}
