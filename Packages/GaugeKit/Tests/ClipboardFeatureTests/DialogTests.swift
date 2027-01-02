import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what the panel's dialogs say, and what confirming them does.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct DialogTests {
    typealias Harness = PanelHarness

    /// The dialog that `action` opens for what is selected.
    func form(_ action: PanelAction, _ harness: Harness) async throws -> DialogForm {
        await harness.model.perform(action)
        let form = try #require(harness.model.form)
        if action == .edit { try #require(await waitUntil { form.text != nil }) }
        return form
    }

    private func save(_ text: String, styles: String? = nil, in harness: Harness) async throws {
        harness.store.wait(1)
        _ = try await harness.store.store.save(StoreHarness.copied(text, styles: styles))
    }

    // MARK: Editing

    @Test func editingSaysThatStylesGo() async throws {
        try await Harness.run { harness async throws in
            try await save("plain", in: harness)
            try await save("styled", styles: #"{\rtf1 \b styled}"#, in: harness)
            await harness.open()
            let styled = try await form(.edit, harness)
            #expect(styled.text == "styled" && styled.hint == .losesStyles)
            // Nothing is lost by looking at it.
            await styled.confirm()?.value
            #expect(harness.model.dialog == nil && harness.model.clips.first?.hasStyles == true)
            let again = try await form(.edit, harness)
            again.text = "changed"
            await again.confirm()?.value
            #expect(harness.model.dialog == nil && harness.model.clips.first?.hasStyles == false)
            #expect(harness.texts == ["changed", "plain"])
            try harness.select("plain")
            #expect(try await form(.edit, harness).hint == nil)
        }
    }

    @Test func aTextOfNothingCannotBeSaved() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await form(.edit, harness)
            form.text = " \n"
            #expect(!form.canConfirm && form.hint == .needsText && form.confirm() == nil)
        }
    }

    @Test func aTextThatCannotBeReadSaysSo() async throws {
        try await Harness.run { harness async throws in
            try await save(String(repeating: "x", count: 100_000), in: harness)
            await harness.open()
            try FileManager.default.removeItem(at: harness.store.directory.appending(path: "Blobs"))
            await harness.model.perform(.edit)
            #expect(await waitUntil { harness.model.dialog == nil })
            #expect(harness.model.problem == .action)
        }
    }

    /// The dialog stays, with what was typed.
    @Test func whatCannotBeSavedIsntLost() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await form(.rename, harness)
            let other = try harness.store.database()
            try other.execute("CREATE TRIGGER full BEFORE UPDATE ON clips BEGIN SELECT RAISE(ABORT, 'full'); END")
            form.name = "Mine"
            await form.confirm()?.value
            #expect(harness.model.form === form && form.name == "Mine" && form.hint == .failed && form.canConfirm)
            try other.execute("DROP TRIGGER full")
            await form.confirm()?.value
            #expect(harness.model.dialog == nil && harness.model.clips.first?.name == "Mine")
        }
    }

    @Test func canceledItChangesNothing() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await form(.edit, harness)
            form.text = "b"
            form.cancel()
            #expect(harness.model.dialog == nil && harness.model.form == nil)
            #expect(try await harness.store.list() == ["a"])
        }
    }

    // MARK: Names

    @Test func anEmptyNameTakesItAway() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let first = try await form(.rename, harness)
            #expect(first.hint == nil)
            first.name = "Mine"
            await first.confirm()?.value
            let second = try await form(.rename, harness)
            #expect(second.name == "Mine" && second.hint == nil)
            second.name = " "
            #expect(second.hint == .losesName)
            await second.confirm()?.value
            #expect(harness.model.clips.first?.name == nil)
        }
    }

    @Test(arguments: ["work", " Work ", "history", "HISTORY", "Pinned", "pInned"])
    func aTakenNameCannotBeAdded(_ name: String) async throws {
        try await Harness.run { harness async throws in
            _ = try await harness.store.store.addCollection("Work", .blue)
            await harness.open()
            let model = harness.model
            model.dialog = .newCollection(for: [])
            let form = try #require(model.form)
            form.name = name
            #expect(form.hint == .nameTaken && !form.canConfirm && form.confirm() == nil)
            form.name = "Travel"
            #expect(form.hint == nil && form.canConfirm)
        }
    }

    /// Nobody did anything wrong by opening it. The button that is off says enough.
    @Test func aMissingNameIsSaidOnceSomethingWasTypedOrTried() async throws {
        try await Harness.run { harness async throws in
            await harness.open()
            let model = harness.model
            model.dialog = .newCollection(for: [])
            let typed = try #require(model.form)
            #expect(typed.hint == nil && !typed.canConfirm)
            typed.name = "T"
            #expect(typed.hint == nil)
            typed.name = ""
            #expect(typed.hint == .needsName && !typed.canConfirm)
            model.dialog = nil
            model.dialog = .newCollection(for: [])
            let tried = try #require(model.form)
            #expect(tried.hint == nil && tried.confirm() == nil)
            #expect(tried.hint == .needsName && model.form === tried)
        }
    }

    /// The lists are called that in the language Gauge is shown in, and in English on every Mac.
    @Test func theListsNamesAreTakenInBothLanguages() {
        for name in ["verlauf", "ANGEHEFTET", "History", "pinned"] {
            #expect(ClipCollection.isReserved(name, translated: ["Verlauf", "Angeheftet"]), "\(name)")
        }
        #expect(!ClipCollection.isReserved("Historical", translated: ["Verlauf", "Angeheftet"]))
    }

    /// Another window made one of this name a moment ago.
    @Test func aNameTakenMeanwhileIsSaid() async throws {
        try await Harness.run { harness async throws in
            await harness.open()
            harness.model.dialog = .newCollection(for: [])
            let form = try #require(harness.model.form)
            form.name = "Work"
            try harness.store.database().execute("INSERT INTO collections(name, color) VALUES ('work', 'red')")
            await form.confirm()?.value
            #expect(harness.model.form === form && form.hint == .nameTaken)
        }
    }

    @Test func anItemGoesIntoTheCollectionJustMade() async throws {
        try await Harness.run { harness async throws in
            _ = try await harness.store.store.addCollection("Work", .red)
            try await harness.open(with: "a", "b")
            let form = try await form(.newCollection, harness)
            // One that no other has.
            #expect(form.color == .orange)
            (form.name, form.color) = (" Travel ", .mint)
            await form.confirm()?.value
            let made = try #require(harness.model.collections.last)
            #expect(made.name == "Travel" && made.color == .mint && harness.model.dialog == nil)
            #expect(harness.model.clips.map(\.collectionID) == [made.id, nil])
        }
    }

    // MARK: Deleting

    @Test func deletingSeveralAsksOnce() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "a", "b", "c", "d", "e")
            await model.perform(.delete)
            #expect(model.dialog == nil && harness.texts == ["d", "c", "b", "a"])
            try harness.select("d", "c", "b")
            let form = try await form(.delete, harness)
            #expect(model.clips.count == 4)
            let hosted = HostedView(PanelView(model: model).frame(height: 338), width: 1_412)
            let found = try await hosted.elements { $0.contains { $0.spoken.contains("Delete 3 items?") } }
            #expect(found.contains { $0.spoken.contains("Delete 3 items?") })
            let first = form.confirm()
            #expect(form.confirm() == nil)
            await first?.value
            #expect(model.dialog == nil && harness.texts == ["a"])
        }
    }

    @Test func whatCannotBeDeletedIsSaid() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            try harness.store.database().execute(
                "CREATE TRIGGER full BEFORE DELETE ON clips BEGIN SELECT RAISE(ABORT, 'full'); END")
            harness.model.selectAll()
            let form = try await form(.delete, harness)
            await form.confirm()?.value
            #expect(form.hint == .notDeleted && form.canConfirm && harness.model.clips.count == 2)
            // The dialog has said it.
            form.cancel()
            #expect(harness.model.dialog == nil && harness.model.problem == nil)
        }
    }

    // MARK: What can't be done

    @Test func whyNothingOpensIsSaid() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            _ = try await harness.store.store.save(StoreHarness.picture())
            try await harness.open(with: "a", "b")
            harness.store.wait(1)
            try await harness.store.save("sample-Token4f7A91c2", isSecret: true)
            await model.load()
            let hidden = try #require(model.clips.first { $0.isSecret }).id
            model.select(hidden, extending: false, range: false)
            await model.perform(.edit)
            await model.perform(.quickLook)
            #expect(harness.requests.notices == [.hidden, .hidden] && harness.requests.quickLooks.isEmpty)
            await model.perform(.showHidden)
            #expect(try await form(.edit, harness).text == "sample-Token4f7A91c2")
            model.dialog = nil
            try harness.select("a", "b")
            await model.perform(.edit)
            model.select(try #require(model.clips.last).id, extending: false, range: false)
            await model.perform(.edit)
            #expect(harness.requests.notices == [.hidden, .hidden, .oneAtATime, .notEditable])
            #expect(model.dialog == nil)
        }
    }

    // MARK: VoiceOver

    /// Nothing behind it can be reached, and all of it has a name.
    @Test func onlyTheDialogIsThere() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            _ = try await form(.newCollection, harness)
            let hosted = HostedView(PanelView(model: harness.model).frame(height: 338), width: 1_412)
            let found = try await hosted.elements { $0.contains { $0.label == "Create" } }
            #expect(!found.contains { $0.label.hasPrefix("Text, a") || $0.label == "Search copied items" })
            for name in ["Name", "Color", "Cancel", "Create"] {
                #expect(found.contains { $0.label == name }, "\(name)")
            }
            let color = try #require(found.first { $0.label == "Color" })
            #expect(color.role == "AXPopUpButton" && color.text == "Red")
            #expect(found.first { $0.label == "Create" }?.isEnabled == false)
            #expect(!found.contains { $0.spoken.contains("A collection needs a name.") })
            harness.model.form?.color = .green
            let other = try await hosted.elements { $0.contains { $0.label == "Color" && $0.text == "Green" } }
            #expect(other.contains { $0.label == "Color" && $0.text == "Green" })
            #expect(harness.model.form?.confirm() == nil)
            let tried = try await hosted.elements { $0.contains { $0.spoken.contains("A collection needs a name.") } }
            #expect(tried.contains { $0.spoken.contains("A collection needs a name.") })
            try #require(found.first { $0.label == "Cancel" }).press()
            #expect(harness.model.dialog == nil)
        }
    }
}
