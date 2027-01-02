import Foundation
import GaugeTestSupport
import Observation
import Testing

@testable import ClipboardFeature

/// Pins that a view which is drawn the moment it hears of a change sees what is new.
///
/// SwiftUI does that when a scroll still waits, as after an arrow key. A view that saw the old value then wouldn't hear
/// of the new one, and a dialog was open that nobody saw.
@MainActor
@Suite(.serialized) struct DrawnAtOnceTests {
    /// What `read` gives when it is read at the moment `change` is told.
    private func told<Value: Sendable>(
        of read: @escaping @MainActor @Sendable () -> Value, by change: () -> Void
    ) -> Value? {
        let seen = watch(read)
        change()
        return seen.value
    }

    private func watch<Value: Sendable>(_ read: @escaping @MainActor @Sendable () -> Value) -> Seen<Value> {
        let seen = Seen<Value>()
        withObservationTracking {
            _ = read()
        } onChange: {
            MainActor.assumeIsolated { seen.value = read() }
        }
        return seen
    }

    private final class Seen<Value: Sendable>: @unchecked Sendable { var value: Value? }

    @Test func aDialogThatOpens() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            let model = harness.model
            let clip = try #require(model.clips.first)
            #expect(told(of: { model.form != nil }, by: { model.dialog = .rename(clip) }) == true)
            #expect(told(of: { model.dialog == nil }, by: { model.dialog = nil }) == true)
            #expect(model.form == nil)
        }
    }

    @Test func whatIsSelectedAndWhatWentWrong() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a", "b")
            let model = harness.model
            let last = try #require(model.clips.last?.id)
            #expect(told(of: { model.selection }, by: { model.move(1) }) == [last])
            #expect(told(of: { model.problem }, by: { model.problem = .tooLong }) == .tooLong)
        }
    }

    /// `@Observable` tells of a part that is changed in place by another way, which is always too early.
    @Test func whatIsChangedInPart() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            let model = harness.model
            let ids = model.clips.map(\.id)
            model.select(ids[1], extending: true, range: false)
            let deselect = { model.select(ids[0], extending: true, range: false) }
            #expect(told(of: { model.selection }, by: deselect) == [ids[1]])
            #expect(told(of: { model.missing }, by: { model.setMissing(ids[0], true) }) == [ids[0]])
            #expect(told(of: { model.missing }, by: { model.setMissing(ids[0], false) }) == [])
            #expect(told(of: { model.total }, by: { model.remove([ids[0]]) }) == 2)
            #expect(told(of: { model.clips.map(\.id) }, by: { model.remove([ids[1]]) }) == [ids[2]])
        }
    }

    /// The panel's button says how many there are.
    @Test func whatIsInTheQueue() async throws {
        try await QueueHarness.run { harness async throws in
            let queue = harness.queue
            let file = try await harness.store.store.save(MadeUpDisks.item(1))
            let text = try await harness.store.store.save(MadeUpDisks.item(1, "b"))
            #expect(told(of: { queue.entries.count }, by: { queue.add([file, text, text]) }) == 3)
            let ids = queue.entries.map(\.id)
            let move = { queue.move(from: [0], to: 2) }
            #expect(told(of: { queue.entries.map(\.id) }, by: move) == [ids[1], ids[0], ids[2]])
            #expect(told(of: { queue.entries.count }, by: { queue.remove(ids[2]) }) == 2)
            let (gone, silent) = (FoundFiles(files: [.gone]), FoundFiles(files: [.unknown]))
            #expect(told(of: { queue.missing }, by: { queue.found(gone, for: file.id) }) == [ids[0]])
            #expect(told(of: { queue.silent }, by: { queue.found(silent, for: file.id) }) == [ids[0]])
            #expect(told(of: { queue.missing }, by: { queue.found(gone, for: file.id) }) == [ids[0]])
            #expect(told(of: { queue.silent }, by: { queue.found(silent, for: file.id) }) == [ids[0]])
            #expect(told(of: { queue.searched }, by: { queue.searched = [ids[0]] }) == [ids[0]])
            #expect(told(of: { queue.missing }, by: { queue.found(gone, for: file.id) }) == [ids[0]])
            #expect(told(of: { queue.missing }, by: { queue.forget([file.id]) }) == [])
            #expect(told(of: { queue.entries.count }, by: { queue.forget([text.id]) }) == 0)
            #expect(told(of: { queue.isOpen }, by: { queue.isOpen = true }) == true)
        }
    }

    @Test func theAppOfAnItem() async {
        let icons = AppIcons(limit: 1) { AppIcons.App(name: $0, icon: nil) }
        let first = watch { icons.apps.keys.sorted() }
        await icons.load("com.a.b")
        #expect(first.value == ["com.a.b"])
        // The one that isn't used any more goes at the same time.
        let second = watch { icons.apps.keys.sorted() }
        await icons.load("com.a.c")
        #expect(second.value == ["com.a.c"])
    }

    /// The panel's messages are about these, and they change while nobody does anything there.
    @Test func whetherItSaves() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            let recorder = harness.model.recorder
            #expect(told(of: { recorder.failedClearing }, by: { recorder.failedClearing = .other }) == .other)
            #expect(told(of: { recorder.hidesFailedClearing }, by: recorder.hideFailedClearing) == true)
            #expect(told(of: { recorder.isPaused }, by: { recorder.isPaused = true }) == true)
        }
    }

    /// It follows the arrow keys, with which the cards scroll.
    @Test func whatQuickLookShows() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            let look = QuickLook(model: harness.model, pictures: Thumbnails(store: harness.model.store))
            let clip = try #require(harness.model.clips.first)
            #expect(told(of: { look.clip?.id }, by: { look.show(clip) }) == clip.id)
            let content = watch { look.content }
            #expect(await waitUntil { look.content == .text("a", isWhole: true) })
            #expect(content.value == look.content)
        }
    }

    @Test func aHiddenTextThatIsShown() async throws {
        try await PanelHarness.run { harness async throws in
            let id = try await harness.store.save("hunter2", isSecret: true).id
            await harness.open()
            let model = harness.model
            let (shown, texts) = (watch { model.revealed }, watch { model.clips.map(\.excerpt) })
            await model.perform(.showHidden)
            #expect(shown.value == [id] && texts.value == ["hunter2"])
        }
    }

    @Test func whatHappensInTheDialog() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            let model = harness.model
            model.dialog = .rename(try #require(model.clips.first))
            let form = try #require(model.form)
            #expect(told(of: { form.name }, by: { form.name = "b" }) == "b")
            var saving: Task<Void, Never>?
            #expect(told(of: { form.isSaving }, by: { saving = form.confirm() }) == true)
            await saving?.value
        }
    }
}
