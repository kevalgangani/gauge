import Testing

@testable import CPUFeature
@testable import SystemKit

@Suite struct CPULoadCalculatorTests {
    @Test func computesLoad() {
        let a = [CPUTicks(user: 100, system: 50, idle: 850, nice: 0)]
        let b = [CPUTicks(user: 150, system: 100, idle: 950, nice: 0)]
        let l = cpuLoad(from: a, to: b)
        #expect(l.total == 0.5)
        #expect(l.user == 0.25)
        #expect(l.system == 0.25)
        #expect(l.perCore == [0.5])
    }

    @Test func niceTicksCountAsUser() {
        let a = [CPUTicks(user: 0, system: 0, idle: 0, nice: 0)]
        let b = [CPUTicks(user: 10, system: 0, idle: 20, nice: 10)]
        let l = cpuLoad(from: a, to: b)
        #expect(l.total == 0.5)
        #expect(l.user == 0.5)
    }

    @Test func totalAggregatesAllCores() {
        let a = [CPUTicks(user: 0, system: 0, idle: 0, nice: 0), CPUTicks(user: 0, system: 0, idle: 0, nice: 0)]
        let b = [CPUTicks(user: 10, system: 0, idle: 0, nice: 0), CPUTicks(user: 0, system: 0, idle: 10, nice: 0)]
        let l = cpuLoad(from: a, to: b)
        #expect(l.perCore == [1, 0])
        #expect(l.total == 0.5)
    }

    @Test func wrappedCountersProduceValidLoad() {
        let a = [CPUTicks(user: .max - 9, system: 0, idle: 0, nice: 0)]
        let b = [CPUTicks(user: 10, system: 0, idle: 20, nice: 0)]
        #expect(cpuLoad(from: a, to: b).total == 0.5)  // 20 user, 20 idle
    }

    @Test func zeroElapsedTicksIsZeroLoad() {
        let a = [CPUTicks(user: 5, system: 5, idle: 5, nice: 0)]
        let l = cpuLoad(from: a, to: a)
        #expect(l.total == 0)
        #expect(!l.total.isNaN)
        // A core that slept all the time has no load, rather than none to do.
        #expect(l.perCore == [nil])
    }

    @Test func mismatchedCoreCountsUseCommonCores() {
        let a = [CPUTicks(user: 0, system: 0, idle: 0, nice: 0)]
        let b = [
            CPUTicks(user: 10, system: 0, idle: 10, nice: 0), CPUTicks(user: 99, system: 0, idle: 0, nice: 0),
        ]
        #expect(cpuLoad(from: a, to: b).perCore == [0.5])
    }

    @Test func newAndExitedProcessesAreIgnored() {
        let a = [
            ProcessCPUTime(pid: 1, startedAt: 1, name: "a", cpuTimeNanos: 0),
            ProcessCPUTime(pid: 2, startedAt: 1, name: "b", cpuTimeNanos: 0),
            ProcessCPUTime(pid: 4, startedAt: 1, name: "old", cpuTimeNanos: 500),
        ]
        let b = [
            ProcessCPUTime(pid: 1, startedAt: 1, name: "a", cpuTimeNanos: 1_000),
            ProcessCPUTime(pid: 3, startedAt: 1, name: "new", cpuTimeNanos: 9_000),
            ProcessCPUTime(pid: 4, startedAt: 2, name: "reused", cpuTimeNanos: 9_000),
            ProcessCPUTime(pid: 2, startedAt: 1, name: "b", cpuTimeNanos: 500),
        ]
        let use = processUse(from: a, to: b, elapsedNanos: 1_000)
        #expect(
            use == [ProcessSample(pid: 1, name: "a", value: 1.0), ProcessSample(pid: 2, name: "b", value: 0.5)])
    }

    /// A program that starts again right away can get the pid of the one before. One that takes another name
    /// while it runs is still the same.
    @Test func aRunIsToldByItsStartAndNotByItsName() {
        let earlier = [
            ProcessCPUTime(pid: 1, startedAt: 1, name: "helper", cpuTimeNanos: 0),
            ProcessCPUTime(pid: 2, startedAt: 1, name: "zsh", cpuTimeNanos: 0),
        ]
        let later = [
            ProcessCPUTime(pid: 1, startedAt: 5, name: "helper", cpuTimeNanos: 900),
            ProcessCPUTime(pid: 2, startedAt: 1, name: "make", cpuTimeNanos: 500),
        ]
        #expect(
            processUse(from: earlier, to: later, elapsedNanos: 1_000) == [
                ProcessSample(pid: 2, name: "make", value: 0.5)
            ])
    }

    @Test func processCounterGoingBackwardsIsSkipped() {
        let a = [ProcessCPUTime(pid: 1, startedAt: 1, name: "a", cpuTimeNanos: 500)]
        let b = [ProcessCPUTime(pid: 1, startedAt: 1, name: "a", cpuTimeNanos: 100)]
        #expect(processUse(from: a, to: b, elapsedNanos: 1_000).isEmpty)
    }

    @Test func noElapsedTimeMeansNoProcessUse() {
        let a = [ProcessCPUTime(pid: 1, startedAt: 1, name: "a", cpuTimeNanos: 0)]
        #expect(processUse(from: a, to: a, elapsedNanos: 0).isEmpty)
    }

    /// Three processes, the first two of one app that together outrank the third.
    @Test func cpuUsageRanksAndCutsAfterAddingUpEachApp() {
        func processes(_ times: [UInt64]) -> [ProcessCPUTime] {
            times.enumerated().map {
                ProcessCPUTime(pid: Int32($0 + 1), startedAt: 1, name: "p\($0 + 1)", cpuTimeNanos: $1)
            }
        }
        let app = "/Applications/App.app"
        let owners = ProcessOwners(
            processes: [
                1: .init(
                    identity: ProcessIdentity(pid: 1, startedAt: 1), executablePath: nil, appPath: app, mayQuit: true),
                2: .init(
                    identity: ProcessIdentity(pid: 2, startedAt: 1), executablePath: nil, appPath: app, mayQuit: true),
            ],
            apps: [app: .init(name: "App", mainPIDs: [1], showTargets: [], quitTargets: [])])
        let second: UInt64 = 1_000_000_000
        let before = snapshot(busy: 0, idle: 0, processes: processes([0, 0, 0]), at: 0)
        let after = CPUSnapshot(
            cores: before.cores, processes: processes([second, second / 2, second * 5 / 4]), owners: owners,
            timestamp: before.timestamp + .seconds(1))

        let grouped = cpuUsage(from: before, to: after, processLimit: 1, groupsByApp: true).processes
        #expect(grouped.map(\.subject.name) == ["App"])
        #expect(grouped.map(\.value) == [1.5])
        let single = cpuUsage(from: before, to: after, processLimit: 2, groupsByApp: false).processes
        #expect(single.map(\.subject.name) == ["p3", "p1"])
        #expect(cpuUsage(from: before, to: after, processLimit: 0, groupsByApp: true).processes.isEmpty)
    }

    @Test func elapsedNanosecondsClampsNegativeDurations() {
        #expect(nanoseconds(in: .milliseconds(1_500)) == 1_500_000_000)
        #expect(nanoseconds(in: .zero) == 0)
        #expect(nanoseconds(in: .seconds(-1)) == 0)
    }
}
