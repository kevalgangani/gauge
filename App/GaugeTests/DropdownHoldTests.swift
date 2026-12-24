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
@Suite(.serialized)
final class DropdownHoldTests {
    private let settings = SettingsStore(defaults: TestDefaults().defaults)
    private let clock = HandClock()
    private let feature = MainFeature(itemIDs: ["main"])

    private func controller() async -> StatusBarController {
        let controller = StatusBarController(
            features: [feature], settings: settings, sampler: Sampler(), activator: QuietDropdownActivator(),
            clock: clock)
        controller.reload()
        await controller.waitForItems()
        return controller
    }

    private func open(_ controller: StatusBarController) async {
        controller.toggleDropdown(itemID: "main")
        #expect(await settles { self.feature.isDetailOpen })
    }

    private func close(_ controller: StatusBarController) async {
        controller.closeAllDropdowns(nil)
        #expect(await settles { !controller.isAnyDropdownOpen && !self.feature.isDetailOpen })
    }

    /// Lets the time pass and the waiting task run.
    private func pass(_ time: Duration) async throws {
        clock.advance(by: time)
        try await Task.sleep(for: .milliseconds(50))
    }

    @Test func aClosedDropdownLetsGoOnlyAfterAMinute() async throws {
        let controller = await controller()
        let content = try #require(controller.entries["main"]?.popoverContent)
        await open(controller)
        await close(controller)
        #expect(await settles { self.clock.sleepers == 1 })
        try await pass(.seconds(59))
        #expect(content.holdsDetail)
        try await pass(.seconds(1))
        #expect(await settles { !content.holdsDetail })
        // The next opening builds it again.
        await open(controller)
        #expect(content.holdsDetail)
        await close(controller)
    }

    @Test func openingAgainWithinTheMinuteStartsItAfresh() async throws {
        let controller = await controller()
        let content = try #require(controller.entries["main"]?.popoverContent)
        await open(controller)
        await close(controller)
        #expect(await settles { self.clock.sleepers == 1 })
        try await pass(.seconds(40))
        await open(controller)
        // Open for longer than the time: nothing is taken from under it.
        try await pass(.seconds(120))
        #expect(content.holdsDetail)
        await close(controller)
        #expect(await settles { self.clock.sleepers == 1 })
        try await pass(.seconds(59))
        #expect(content.holdsDetail)
        try await pass(.seconds(1))
        #expect(await settles { !content.holdsDetail })
    }

    /// An alert or a shortcut may open a dropdown at the very moment it lets go.
    @Test func openingAsItLetsGoShowsIt() async throws {
        let controller = await controller()
        let content = try #require(controller.entries["main"]?.popoverContent)
        await open(controller)
        await close(controller)
        #expect(await settles { self.clock.sleepers == 1 })
        // The time is up, but the task that waits for it has not had its turn.
        clock.advance(by: .seconds(60))
        #expect(controller.openDropdown(for: AlertTarget(featureID: MainFeature.id, itemID: "main")))
        #expect(await settles { self.feature.isDetailOpen })
        try await Task.sleep(for: .milliseconds(50))
        #expect(content.holdsDetail)
        await close(controller)
    }

    @Test func pausedItLetsGoAndOpensAgain() async throws {
        let controller = await controller()
        let content = try #require(controller.entries["main"]?.popoverContent)
        controller.pause.setPaused(true)
        controller.toggleDropdown(itemID: "main")
        #expect(await settles { controller.shownDropdownIDs == ["main"] })
        controller.closeAllDropdowns(nil)
        #expect(await settles { self.clock.sleepers == 1 })
        try await pass(.seconds(60))
        #expect(await settles { !content.holdsDetail })
        controller.toggleDropdown(itemID: "main")
        #expect(content.holdsDetail)
        #expect(await settles { controller.shownDropdownIDs == ["main"] })
        controller.closeAllDropdowns(nil)
    }

    @Test func theCombinedDropdownLetsGoToo() async throws {
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "main", style: .value)]
        settings.combinedDropdownModules = [MainFeature.id]
        let controller = await controller()
        let content = try #require(controller.combined?.popoverContent)
        controller.toggleCombinedDropdown()
        #expect(await settles { controller.isCombinedDropdownShown })
        controller.closeAllDropdowns(nil)
        #expect(await settles { self.clock.sleepers == 1 })
        try await pass(.seconds(60))
        #expect(await settles { !content.holdsDetail })
        controller.toggleCombinedDropdown()
        #expect(content.holdsDetail)
        #expect(await settles { controller.isCombinedDropdownShown })
        // And the way there and back, in the one built again.
        controller.showModuleInCombined(feature)
        #expect(await settles { self.feature.isDetailOpen })
        controller.closeAllDropdowns(nil)
    }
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
