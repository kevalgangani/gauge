import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing
import os

@testable import Gauge

/// What a closed dropdown drew stays for a minute, so that opening it again soon is instant and finds
/// everything as it was; after that it is let go of, and built again for the next opening.
@MainActor
@Suite(.showsNothing, .serialized)
final class DropdownHoldTests {
    private let settings = SettingsStore(defaults: TestDefaults().defaults)
    private let clock = HandClock()
    private let feature = MainFeature(itemIDs: ["main"])

    private func controller() async -> StatusBarController {
        let controller = StatusBarController(
            features: [feature], settings: settings, sampler: Sampler(), activator: QuietActivator(),
            clock: clock)
        controller.reload()
        await controller.waitForItems()
        return controller
    }

    private func open(_ controller: StatusBarController) async {
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { self.feature.isDetailOpen })
    }

    private func close(_ controller: StatusBarController) async {
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !controller.isAnyDropdownOpen && !self.feature.isDetailOpen })
    }

    @Test func aClosedDropdownLetsGoOnlyAfterAMinute() async throws {
        let controller = await controller()
        let content = try #require(controller.entries["main"]?.popoverContent)
        await open(controller)
        await close(controller)
        #expect(await waitUntil { self.clock.sleepers == 1 })
        // Nothing woke, so nothing can have been let go of.
        clock.advance(by: .seconds(59))
        #expect(clock.sleepers == 1 && content.holdsDetail)
        clock.advance(by: .seconds(1))
        #expect(await waitUntil { !content.holdsDetail })
        // The next opening builds it again.
        await open(controller)
        #expect(content.holdsDetail)
        await close(controller)
    }

    /// Not only its flag says so: what its views held is freed.
    @Test func whatTheViewsOfAClosedDropdownHeldIsFreed() async throws {
        let feature = HoldingFeature(itemIDs: ["main"])
        let controller = StatusBarController(
            features: [feature], settings: settings, sampler: Sampler(), activator: QuietActivator(), clock: clock)
        controller.reload()
        await controller.waitForItems()
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { feature.held != nil })
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { self.clock.sleepers == 1 })
        #expect(feature.held != nil)
        clock.advance(by: .seconds(60))
        #expect(await waitUntil { feature.held == nil })
    }

    @Test func openingAgainWithinTheMinuteStartsItAfresh() async throws {
        let controller = await controller()
        let content = try #require(controller.entries["main"]?.popoverContent)
        await open(controller)
        await close(controller)
        #expect(await waitUntil { self.clock.sleepers == 1 })
        clock.advance(by: .seconds(40))
        await open(controller)
        // Nothing waits any more: however long it stays open, nothing is taken from under it.
        #expect(await waitUntil { self.clock.sleepers == 0 })
        clock.advance(by: .seconds(120))
        #expect(content.holdsDetail)
        await close(controller)
        #expect(await waitUntil { self.clock.sleepers == 1 })
        clock.advance(by: .seconds(59))
        #expect(clock.sleepers == 1 && content.holdsDetail)
        clock.advance(by: .seconds(1))
        #expect(await waitUntil { !content.holdsDetail })
    }

    /// An alert or a shortcut may open a dropdown at the very moment it lets go.
    @Test func openingAsItLetsGoShowsIt() async throws {
        let controller = await controller()
        let content = try #require(controller.entries["main"]?.popoverContent)
        await open(controller)
        await close(controller)
        #expect(await waitUntil { self.clock.sleepers == 1 })
        // The time is up, but the task that waits for it has not had its turn.
        let release = try #require(content.release)
        clock.advance(by: .seconds(60))
        #expect(controller.openDropdown(for: AlertTarget(featureID: MainFeature.id, itemID: "main")))
        await release.value
        #expect(content.holdsDetail)
        #expect(await waitUntil { self.feature.isDetailOpen })
        await close(controller)
    }

    @Test func pausedItLetsGoAndOpensAgain() async throws {
        let controller = await controller()
        let content = try #require(controller.entries["main"]?.popoverContent)
        controller.pause.setPaused(true)
        controller.toggleDropdown(itemID: "main")
        #expect(await waitUntil { controller.shownDropdownIDs == ["main"] })
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { self.clock.sleepers == 1 })
        clock.advance(by: .seconds(60))
        #expect(await waitUntil { !content.holdsDetail })
        controller.toggleDropdown(itemID: "main")
        #expect(content.holdsDetail)
        #expect(await waitUntil { controller.shownDropdownIDs == ["main"] })
        controller.closeAllDropdowns(nil)
    }

    @Test func theCombinedDropdownLetsGoToo() async throws {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        settings.combinedDropdownModules = [MainFeature.id]
        let controller = await controller()
        let content = try #require(controller.combined?.popoverContent)
        controller.toggleCombinedDropdown()
        #expect(await waitUntil { controller.isCombinedDropdownShown })
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { self.clock.sleepers == 1 })
        clock.advance(by: .seconds(60))
        #expect(await waitUntil { !content.holdsDetail })
        controller.toggleCombinedDropdown()
        #expect(content.holdsDetail)
        #expect(await waitUntil { controller.isCombinedDropdownShown })
        // And the way there and back, in the one built again.
        controller.showModuleInCombined(feature)
        #expect(await waitUntil { self.feature.isDetailOpen })
        controller.closeAllDropdowns(nil)
    }
}

/// What a view of the dropdown holds for as long as it is there.
private final class Held {}

private struct HoldingView: View {
    let report: @MainActor (Held) -> Void
    @State private var held = Held()

    var body: some View {
        report(held)
        return Color.clear.frame(width: 100, height: 40)
    }
}

/// A module whose dropdown says what its view holds, without keeping it.
private final class HoldingFeature: RelatedTestFeature {
    private(set) weak var held: Held?

    override var detailView: AnyView { AnyView(HoldingView { [weak self] in self?.held = $0 }) }
}

/// A clock a test moves by hand.
final class HandClock: Clock {
    struct Instant: InstantProtocol {
        var offset: Duration = .zero
        func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Duration { other.offset - offset }
        static func < (lhs: Instant, rhs: Instant) -> Bool { lhs.offset < rhs.offset }
    }

    private struct State {
        var now = Instant()
        var waiting: [UUID: (deadline: Instant, wake: CheckedContinuation<Void, any Error>)] = [:]
        var cancelled: Set<UUID> = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var now: Instant { state.withLock { $0.now } }
    var minimumResolution: Duration { .zero }
    /// How many wait for a time still to come.
    var sleepers: Int { state.withLock { $0.waiting.count } }

    func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.now = state.now.advanced(by: duration)
            let due = state.waiting.filter { $0.value.deadline <= state.now }
            for id in due.keys { state.waiting[id] = nil }
            return due.values.map(\.wake)
        }
        for wake in due { wake.resume() }
    }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, any Error>) in
                let now = state.withLock { state -> Result<Void, any Error>? in
                    if state.cancelled.remove(id) != nil { return .failure(CancellationError()) }
                    if deadline <= state.now { return .success(()) }
                    state.waiting[id] = (deadline, wake)
                    return nil
                }
                if let now { wake.resume(with: now) }
            }
        } onCancel: {
            let wake = state.withLock { state -> CheckedContinuation<Void, any Error>? in
                guard let waiting = state.waiting.removeValue(forKey: id) else {
                    state.cancelled.insert(id)
                    return nil
                }
                return waiting.wake
            }
            wake?.resume(throwing: CancellationError())
        }
    }
}
