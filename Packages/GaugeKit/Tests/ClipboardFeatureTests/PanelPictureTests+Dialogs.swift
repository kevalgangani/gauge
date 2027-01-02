import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// The dialogs of the panel, and Quick Look.
extension PanelPictureTests {
    /// Opens the dialog of `action` for the item that begins with `text`, and draws it.
    private func draw(_ action: PanelAction, _ text: String, _ harness: Harness, named name: String) async throws {
        let model = harness.model
        // Nothing opens behind a dialog.
        model.dialog = nil
        let clip = try #require(model.clips.first { $0.excerpt.hasPrefix(text) })
        model.select(clip.id, extending: false, range: false)
        await model.perform(action)
        let asked: PanelDialog? =
            switch action {
            case .edit: .edit(clip)
            case .rename: .rename(clip)
            case .newCollection: .newCollection(for: [clip.id])
            default: nil
            }
        // Or the picture would be of something else.
        try #require(asked != nil && model.dialog == asked)
        let form = try #require(model.form)
        if action == .edit { try #require(await waitUntil { form.text != nil }) }
        try await write(panel: model, named: name)
    }

    @Test func dialogs() async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            _ = try await harness.store.store.save(
                StoreHarness.copied("Meet at the harbor at six.", styles: #"{\rtf1 \b Meet}"#))
            await harness.open()
            let model = harness.model
            try await draw(.edit, "Ask about", harness, named: "dialog-edit")
            try await write(glass: model, named: "native-dialog-edit")
            try await write(panel: model, named: "dialog-edit-low", width: 996, height: 272)
            let edited = try #require(model.form)
            edited.refusePaste()
            try await write(panel: model, named: "dialog-edit-too-long")
            try await draw(.edit, "let history", harness, named: "dialog-edit-code")
            try await draw(.edit, "Meet at", harness, named: "dialog-edit-styles")
            try await draw(.rename, "14 Harbour", harness, named: "dialog-name")
            try await draw(.newCollection, "Ask about", harness, named: "dialog-collection")
            let form = try #require(model.form)
            form.name = "travel"
            try await write(panel: model, named: "dialog-collection-taken")
            try await write(panel: model, named: "dialog-collection-low", width: 996, height: 272)
            try await write(
                PanelView(model: model).environment(\.layoutDirection, .rightToLeft)
                    .environment(\._colorSchemeContrast, .increased),
                named: "dialog-collection-right-to-left-contrast", size: PanelViewTests.size)
            model.dialog = nil
            for index in [1, 2, 3] { model.select(model.clips[index].id, extending: index != 1, range: false) }
            let ids = model.selection
            await model.perform(.delete)
            try #require(ids.count == 3 && model.dialog == .delete(ids))
            try await write(panel: model, named: "dialog-delete")
        }
    }

    /// An item that was deleted while it was edited, and one that is too long for that.
    @Test func whatCannotBeEdited() async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            let lines = String(repeating: "The path follows the river to the old mill. ", count: 1_000)
            try await harness.store.save(lines)
            await harness.open()
            let model = harness.model
            await model.perform(.edit)
            try #require(model.dialog == nil && model.problem == .tooLong)
            try await write(panel: model, named: "panel-too-long")
            try await draw(.edit, "Ask about", harness, named: "dialog-edit-before")
            let form = try #require(model.form)
            form.text = "Ask about the venue before Thursday."
            try await harness.store.store.delete(model.selection)
            await form.confirm()?.value
            try #require(form.hint == .deleted)
            try await write(panel: model, named: "dialog-edit-deleted")
        }
    }

    @Test func quickLook() async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            try await Clips.withFiles(["Floor plan.txt", "Guest list.txt", "Venue.webloc"]) { files in
                for file in files { try Data("Twelve chairs by the window, two long tables.".utf8).write(to: file) }
                _ = try await harness.store.store.save(Clips.files(Array(files.prefix(2))))
                harness.store.wait(1)
                _ = try await harness.store.store.save(Clips.files([files[2]]))
                await harness.open()
                let model = harness.model
                let look = QuickLook(model: model, pictures: Thumbnails(store: model.store, most: 2, areLarge: true))
                let samples: [(String, (Clip) -> Bool)] = [
                    ("quick-look", { $0.kind == .image }), ("quick-look-text", { $0.excerpt.hasPrefix("let history") }),
                    ("quick-look-color", { $0.kind == .color }), ("quick-look-hidden", \.isSecret),
                    ("quick-look-web", { $0.kind == .files && $0.excerpt.contains("Venue") }),
                    ("quick-look-files", { $0.kind == .files && $0.excerpt.contains("Floor") }),
                ]
                for (name, isIt) in samples {
                    let clip = try #require(model.clips.first(where: isIt))
                    look.show(clip)
                    try #require(await waitUntil { look.clip == clip && look.content != .loading })
                    try await write(look, over: model, named: name)
                }
                look.close()
            }
        }
    }

    /// The panel with Quick Look over it, as both lie on a screen.
    private func write(_ look: QuickLook, over model: PanelModel, named name: String) async throws {
        let visible = CGRect(x: 0, y: 0, width: 1_440, height: 860)
        let size = QuickLookSize.size(for: look.content, within: PanelPlacement.mostForQuickLook(in: visible))
        let (place, panel) = (PanelPlacement.quickLook(size, in: visible), PanelPlacement.frame(in: visible))
        let both = ZStack(alignment: .bottomLeading) {
            PanelView(model: model).frame(width: panel.width, height: panel.height)
                .offset(x: panel.minX, y: -panel.minY)
            QuickLookBox(look: look).frame(width: place.width, height: place.height)
                .shadow(color: .black.opacity(0.35), radius: 20, y: 8).offset(x: place.minX, y: -place.minY)
        }
        .frame(width: visible.width, height: visible.height, alignment: .bottomLeading)
        try await write(both, named: name, size: visible.size)
    }
}
