import Foundation
import GaugeCore
import GaugeTestSupport
import SystemKit
import Testing

@testable import CPUFeature
@testable import MemoryFeature
@testable import NetworkFeature

/// A module that was switched off while it was reading shows nothing of that once it is on again.
///
/// The GPU's is among its own tests, which hold its reader the same way.
@Suite(.serialized) @MainActor struct ReadingsOfStoppedModulesTests {
    private let readings = MadeUpReadings(isStrained: false, isOffline: false, count: 3)

    /// Has `sample` read twice, stops during the second reading and lets that end.
    private func stop(during reads: Held, _ sample: @escaping @MainActor () async -> Void, _ stop: () -> Void) async {
        reads.goOn.signal()
        await sample()
        let second = Task { await sample() }
        #expect(await waitUntil { reads.count == 2 })
        stop()
        reads.goOn.signal()
        await second.value
    }

    @Test func aLoadStillBeingReadIsDropped() async {
        let reads = Held()
        let cpu = CPUMonitor(reader: HeldCPU(reads: reads, readings: ReadScript(values: readings.cpu)))
        await stop(during: reads, cpu.model.sample, cpu.stop)
        #expect(cpu.model.load == nil && cpu.model.loadAverage == nil && !cpu.model.hasBaseline)
        #expect(cpu.model.history.elements.isEmpty && cpu.model.loadState == .loading)
    }

    @Test func theMemoryStillBeingReadIsDropped() async {
        let reads = Held()
        let memory = MemoryMonitor(reader: HeldMemory(reads: reads, readings: ReadScript(values: readings.memory)))
        await stop(during: reads, memory.model.sample, memory.stop)
        #expect(memory.model.usage == nil && memory.model.pressure == nil && memory.model.swap == nil)
        #expect(memory.model.history.count == 1 && memory.model.status == .stale)
    }

    /// What was counted stays, and so do the adapters, which Settings offers while nothing is read.
    @Test func theTrafficStillBeingReadIsDropped() async {
        let reads = Held()
        let model = NetworkModel(reader: HeldNetwork(reads: reads, readings: ReadScript(values: readings.network)))
        await stop(during: reads, model.sample, model.clear)
        #expect(model.latest == nil && model.usage == nil && !model.hasBaseline)
        #expect(model.downloadHistory.elements.isEmpty && model.status == .stale)
        #expect(model.ports.map(\.bsdName) == ["en0"])
    }
}

/// Holds each read until the test lets it go on.
private final class Held: Sendable {
    let goOn = DispatchSemaphore(value: 0)
    private let reads = ReadScript<Void>(values: [()])

    /// How many reads have begun.
    var count: Int { reads.readCount }

    func wait() throws {
        try reads.next()
        goOn.wait()
    }
}

private struct HeldCPU: CPUReading {
    let reads: Held
    let readings: ReadScript<CPUSnapshot>
    func read(includeProcesses: Bool) throws -> CPUSnapshot {
        try reads.wait()
        return try readings.next()
    }
}

private struct HeldMemory: MemoryReading {
    let reads: Held
    let readings: ReadScript<MemorySnapshot>
    func read(includeProcesses: Bool) throws -> MemorySnapshot {
        try reads.wait()
        return try readings.next()
    }
}

private struct HeldNetwork: NetworkReading {
    let reads: Held
    let readings: ReadScript<NetworkSnapshot>
    func read(includeWiFi: Bool) throws -> NetworkSnapshot {
        try reads.wait()
        return try readings.next()
    }
}
