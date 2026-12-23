import AppKit
import Foundation
import GaugeCore
import SwiftUI
import Testing

@testable import NetworkFeature
@testable import SystemKit

/// Polls `condition` on the main actor until it holds or `timeout` passes.
@MainActor private func waitUntil(
    timeout: Duration = .seconds(10), _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}

private func traffic(_ pid: Int32, _ download: Double) -> ProcessTraffic {
    ProcessTraffic(pid: pid, name: "p\(pid)", download: download, upload: 0)
}

@Suite @MainActor struct NetworkProcessModelTests {
    @Test func nothingIsSampledUntilOpened() async {
        let reader = FakeProcessReader()
        let model = NetworkProcessModel(reader: reader, pause: .milliseconds(1))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(reader.readCount == 0)
        #expect(model.processes == nil)
    }

    @Test func listsTheBusiestFiveWhileOpen() async {
        let all = (1...7).map { traffic(Int32($0), Double($0) * 100) }
        let model = NetworkProcessModel(reader: FakeProcessReader([.success(all)]), pause: .milliseconds(1))
        model.open()
        #expect(await waitUntil { model.processes != nil })
        #expect(model.processes?.map(\.subject.name) == ["p7", "p6", "p5", "p4", "p3"])
        #expect(model.status == .ok)
        model.close()
    }

    /// The five rows are counted after adding up, and switching applies to the sample at hand.
    @Test func groupsByAppUntilTurnedOff() async {
        let app = "/Applications/App.app"
        func process(_ pid: Int32) -> ProcessOwners.Process {
            .init(identity: ProcessIdentity(pid: pid, startedAt: 1), executablePath: nil, appPath: app, mayQuit: true)
        }
        let owners = ProcessOwners(
            processes: [1: process(1), 2: process(2)],
            apps: [app: .init(name: "App", mainPIDs: [1], showTargets: [], quitTargets: [])])
        let all = [traffic(1, 40), traffic(2, 40)] + (3...8).map { traffic(Int32($0), Double($0) * 10) }
        let model = NetworkProcessModel(
            reader: FakeProcessReader([.success(all)], owners: owners), pause: .seconds(60))
        model.open()
        #expect(await waitUntil { model.processes != nil })
        #expect(model.processes?.map(\.subject.name) == ["App", "p8", "p7", "p6", "p5"])
        #expect(model.processes?.first?.value == TrafficRates(download: 80, upload: 0))
        model.groupsProcesses = false
        #expect(model.processes?.map(\.subject.name) == ["p8", "p7", "p6", "p5", "p1"])
        model.close()
    }

    @Test func aFailureKeepsTheListAsStaleThenUnavailable() async {
        let reader = FakeProcessReader([.success([traffic(1, 10)]), .failure(ReadFailure())])
        let model = NetworkProcessModel(reader: reader, pause: .milliseconds(1))
        model.open()
        #expect(await waitUntil { model.status == .unavailable })
        #expect(model.processes?.map(\.subject.name) == ["p1"])
        model.close()
    }

    @Test func aFirstFailureIsUnavailable() async {
        let model = NetworkProcessModel(reader: FakeProcessReader([.failure(ReadFailure())]), pause: .milliseconds(1))
        model.open()
        #expect(await waitUntil { model.status == .unavailable })
        model.close()
    }

    @Test func closingStopsSampling() async {
        let reader = FakeProcessReader()
        let model = NetworkProcessModel(reader: reader, pause: .milliseconds(1))
        model.open()
        #expect(await waitUntil { reader.readCount >= 2 })
        model.close()
        let reads = reader.readCount
        try? await Task.sleep(for: .milliseconds(30))
        #expect(reader.readCount <= reads + 1)
    }

    /// Closing cancels the nettop run in flight instead of leaving it to finish.
    @Test func closingCancelsTheRunInFlight() async {
        let reader = GatedProcessReader()
        let model = NetworkProcessModel(reader: reader, pause: .milliseconds(1))
        model.open()
        #expect(await waitUntil { reader.activeCount == 1 })
        model.close()
        #expect(await waitUntil { reader.cancellations == 1 })
        #expect(await waitUntil { reader.activeCount == 0 })
    }

    /// Reopening while a cancelled run is still ending waits for it: never two at once.
    @Test func reopeningNeverOverlapsRuns() async {
        let reader = GatedProcessReader(honoursCancellation: false)
        let model = NetworkProcessModel(reader: reader, pause: .milliseconds(1))
        model.open()
        #expect(await waitUntil { reader.activeCount == 1 })
        model.close()
        model.open()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(reader.readCount == 1)
        reader.release()
        #expect(await waitUntil { reader.readCount >= 2 })
        model.close()
        #expect(reader.mostActive == 1)
    }

    @Test func theRowShowsBothRates() {
        let rates = TrafficRates(download: 52_000, upload: 4_100)
        let en = Locale(identifier: "en_US")
        #expect(
            NetworkProcessesTile.value(rates)
                == "↓ \(RateFormat.rate(52_000, locale: en))  ↑ \(RateFormat.rate(4_100, locale: en))")
    }

    @Test(arguments: [SampleStatus.ok, .stale, .unavailable])
    func theTileRenders(status: SampleStatus) {
        let row = ProcessListRow(
            subject: ProcessSubject(pid: 1, name: "p1"), value: TrafficRates(download: 10, upload: 0))
        let tile = NetworkProcessesTile(processes: [row], status: status).frame(width: 300)
        #expect(NSHostingView(rootView: tile).fittingSize.height > 0)
    }
}
