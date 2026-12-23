/// One process's reading in a sample, before the list is grouped, ranked and cut.
public struct ProcessSample<Value: Sendable>: Sendable {
    /// Process identifier.
    public let pid: Int32
    /// The name its row shows when it isn't grouped into an app's.
    public let name: String
    /// What was measured, for example CPU use or bytes.
    public let value: Value

    /// Creates a sample.
    public init(pid: Int32, name: String, value: Value) {
        self.pid = pid
        self.name = name
        self.value = value
    }
}

extension ProcessSample: Equatable where Value: Equatable {}

/// The processes whose readings an app's row adds up: the highest by name, the others together.
public struct ProcessBreakdown<Value: Sendable>: Sendable {
    /// One process of the app.
    public struct Member: Sendable, Identifiable {
        /// Its process identifier.
        public let id: Int32
        /// Its own name, such as a helper's.
        public let name: String
        /// Its reading.
        public let value: Value

        /// Creates a member.
        public init(id: Int32, name: String, value: Value) {
            self.id = id
            self.name = name
            self.value = value
        }
    }

    /// How many processes are named.
    static var memberLimit: Int { 3 }

    /// The highest processes, highest first; empty when the row is a single process.
    public let members: [Member]
    /// How many more processes there are.
    public let otherCount: Int
    /// Their readings added up; nil when there are no more.
    public let otherValue: Value?

    /// Whether there is nothing the row itself doesn't say.
    public var isEmpty: Bool { members.isEmpty }

    /// Creates a breakdown; without arguments, that of a single process.
    public init(members: [Member] = [], otherCount: Int = 0, otherValue: Value? = nil) {
        self.members = members
        self.otherCount = otherCount
        self.otherValue = otherValue
    }
}

extension ProcessBreakdown: Equatable where Value: Equatable {}
extension ProcessBreakdown.Member: Equatable where Value: Equatable {}

/// One row of a process list: what it stands for, and its reading.
public struct ProcessListRow<Value: Sendable>: Sendable, Identifiable {
    /// The app or process.
    public let subject: ProcessSubject
    /// Its reading; for an app, its processes' readings added up.
    public let value: Value
    /// The processes behind `value`; empty for a single process.
    public let breakdown: ProcessBreakdown<Value>
    /// The subject's id.
    public var id: ProcessSubject.RowID { subject.id }

    /// Creates a row.
    public init(subject: ProcessSubject, value: Value, breakdown: ProcessBreakdown<Value> = ProcessBreakdown()) {
        self.subject = subject
        self.value = value
        self.breakdown = breakdown
    }
}

extension ProcessListRow: Equatable where Value: Equatable {}

/// What a row of a process list stands for, an app with its helpers or a single process, and
/// what can be done with it.
public struct ProcessSubject: Sendable, Equatable, Identifiable {
    /// Tells rows apart, and stays the same from one sample to the next.
    public enum RowID: Hashable, Sendable {
        /// An app, by its bundle's path.
        case app(path: String)
        /// A process; the start time is nil when it wasn't found in the process table.
        case process(pid: Int32, startedAt: UInt64?)
    }

    /// Tells rows apart.
    public let id: RowID
    /// The name to show.
    public let name: String
    /// The app's bundle, when the row is an app or an app's main process.
    public let appPath: String?
    /// What Show in Finder selects: the app, or the process's executable; nil when unknown.
    public let filePath: String?
    /// The app's main processes, when the app has windows to show; else empty.
    public let showTargets: [ProcessIdentity]
    /// The processes that quitting ends; empty when Gauge mustn't quit them.
    public let quitTargets: [ProcessIdentity]

    /// Creates a subject.
    public init(
        id: RowID, name: String, appPath: String? = nil, filePath: String? = nil, showTargets: [ProcessIdentity] = [],
        quitTargets: [ProcessIdentity] = []
    ) {
        self.id = id
        self.name = name
        self.appPath = appPath
        self.filePath = filePath
        self.showTargets = showTargets
        self.quitTargets = quitTargets
    }

    /// A process nothing more is known of, so nothing can be done with it.
    public init(pid: Int32, name: String) {
        self.init(id: .process(pid: pid, startedAt: nil), name: name)
    }
}

/// Which app each process belongs to at one moment, from ``ProcessDirectory/owners()``.
/// It turns the readings of a sample into the rows of a list.
public struct ProcessOwners: Sendable, Equatable {
    struct Process: Sendable, Equatable {
        let identity: ProcessIdentity
        let executablePath: String?
        /// The app it belongs to.
        let appPath: String?
        let mayQuit: Bool
    }

    struct App: Sendable, Equatable {
        let name: String
        let mainPIDs: Set<Int32>
        let showTargets: [ProcessIdentity]
        let quitTargets: [ProcessIdentity]
    }

    let processes: [Int32: Process]
    let apps: [String: App]

    /// Nothing known: every process gets a row of its own with nothing to do. For samples
    /// taken without processes, tests and previews.
    public static let none = ProcessOwners(processes: [:], apps: [:])

    /// The `limit` highest rows for `samples`, highest first.
    ///
    /// Readings are added up before the list is ranked and cut, so an app whose helpers are
    /// each small still gets its place. Equal rows keep the order of their lowest pid.
    ///
    /// - Parameters:
    ///   - samples: Every process's reading, uncut and in any order.
    ///   - byApp: Whether to add up the processes of each app; else each process is a row.
    ///   - limit: The number of rows to keep.
    ///   - add: Adds two readings.
    ///   - rank: What rows are ordered by.
    public func rows<Value: Sendable, Rank: Comparable>(
        for samples: [ProcessSample<Value>], byApp: Bool, limit: Int, adding add: (Value, Value) -> Value,
        rankedBy rank: (Value) -> Rank
    ) -> [ProcessListRow<Value>] {
        guard limit > 0 else { return [] }
        var groups: [Key: (first: ProcessSample<Value>, value: Value)] = [:]
        for sample in samples {
            let key = key(for: sample.pid, byApp: byApp)
            if let group = groups[key] {
                groups[key] = (sample.pid < group.first.pid ? sample : group.first, add(group.value, sample.value))
            } else {
                groups[key] = (sample, sample.value)
            }
        }
        let ranked = groups.map {
            (key: $0.key, first: $0.value.first, value: $0.value.value, rank: rank($0.value.value))
        }
        .sorted { $0.rank != $1.rank ? $0.rank > $1.rank : $0.first.pid < $1.first.pid }
        let kept = ranked.prefix(limit)
        let breakdowns = breakdowns(
            of: Set(kept.map(\.key)), in: samples, byApp: byApp, adding: add, rankedBy: rank)
        return kept.map {
            ProcessListRow(
                subject: subject($0.key, $0.first), value: $0.value,
                breakdown: breakdowns[$0.key] ?? ProcessBreakdown())
        }
    }

    /// The processes behind each of the apps `keys`, for those with more than one. Only for the
    /// rows a list keeps: the names of hundreds of other processes would be sorted for nothing.
    private func breakdowns<Value: Sendable, Rank: Comparable>(
        of keys: Set<Key>, in samples: [ProcessSample<Value>], byApp: Bool, adding add: (Value, Value) -> Value,
        rankedBy rank: (Value) -> Rank
    ) -> [Key: ProcessBreakdown<Value>] {
        let groups = Dictionary(grouping: samples) { key(for: $0.pid, byApp: byApp) }
        return groups.filter { keys.contains($0.key) && $0.value.count > 1 }.mapValues { samples in
            let ranked = samples.map { (sample: $0, rank: rank($0.value)) }
                .sorted { $0.rank != $1.rank ? $0.rank > $1.rank : $0.sample.pid < $1.sample.pid }
                .map(\.sample)
            let limit = ProcessBreakdown<Value>.memberLimit
            let others = ranked.dropFirst(limit)
            return ProcessBreakdown(
                members: ranked.prefix(limit).map { .init(id: $0.pid, name: $0.name, value: $0.value) },
                otherCount: others.count,
                otherValue: others.first.map { first in others.dropFirst().reduce(first.value) { add($0, $1.value) } })
        }
    }

    private func key(for pid: Int32, byApp: Bool) -> Key {
        (byApp ? processes[pid]?.appPath : nil).map(Key.app) ?? .process(pid)
    }

    private enum Key: Hashable {
        case app(String)
        case process(Int32)
    }

    private func subject<Value>(_ key: Key, _ sample: ProcessSample<Value>) -> ProcessSubject {
        if case .app(let path) = key, let app = apps[path] {
            return ProcessSubject(
                id: .app(path: path), name: app.name, appPath: path, filePath: path, showTargets: app.showTargets,
                quitTargets: app.quitTargets)
        }
        guard let process = processes[sample.pid] else { return ProcessSubject(pid: sample.pid, name: sample.name) }
        // An app's main process listed by itself is still the app, to show or find in Finder.
        let appPath = process.appPath.flatMap { apps[$0]?.mainPIDs.contains(sample.pid) == true ? $0 : nil }
        return ProcessSubject(
            id: .process(pid: sample.pid, startedAt: process.identity.startedAt), name: sample.name, appPath: appPath,
            filePath: appPath ?? process.executablePath,
            showTargets: appPath.flatMap { apps[$0]?.showTargets } ?? [],
            quitTargets: process.mayQuit ? [process.identity] : [])
    }
}
