import Foundation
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
        let seen = Seen<Value>()
        withObservationTracking {
            _ = read()
        } onChange: {
            MainActor.assumeIsolated { seen.value = read() }
        }
        change()
        return seen.value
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
