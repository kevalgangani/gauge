import Foundation
import SystemKit

/// One process's network traffic over a sample.
struct ProcessTraffic: Equatable, Sendable {
    /// The process identifier.
    let pid: Int32
    /// The process name as nettop reports it (cut to 15 characters by the kernel).
    let name: String
    /// What it receives and sends.
    let rates: TrafficRates

    init(pid: Int32, name: String, download: Double, upload: Double) {
        self.pid = pid
        self.name = name
        self.rates = TrafficRates(download: download, upload: upload)
    }
}

/// The traffic of a process, or of an app's processes together.
struct TrafficRates: Equatable, Sendable {
    /// Bytes received per second.
    let download: Double
    /// Bytes sent per second.
    let upload: Double

    /// Both directions together, for ranking.
    var total: Double { download + upload }

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(download: lhs.download + rhs.download, upload: lhs.upload + rhs.upload)
    }
}

/// Reads each process's current network traffic. The app runs `nettop`; tests use a fake.
protocol NetworkProcessReading: Sendable {
    /// Every process's traffic over a short sample. May take about a second.
    func read() async throws -> [ProcessTraffic]
    /// Which app each running process belongs to, asked after a read. May block briefly.
    func owners() -> ProcessOwners
}

extension NetworkProcessReading {
    /// Nothing known, for tests and previews: every process gets its own row.
    func owners() -> ProcessOwners { .none }
}

/// Runs `nettop` through ``NetworkProcessReport`` and parses its CSV.
struct SystemNetworkProcessReader: NetworkProcessReading {
    private let directory = ProcessDirectory()

    func owners() -> ProcessOwners { directory.owners() }

    func read() async throws -> [ProcessTraffic] {
        let data = try await NetworkProcessReport.read()
        return NettopParser.parse(data, seconds: NetworkProcessReport.sampleSeconds)
    }
}

/// Parses `nettop -P -x -J bytes_in,bytes_out` CSV. Pure, so it is tested with recorded output.
///
/// Each sample starts with a header line beginning `,bytes_in,bytes_out`; only the last
/// sample is read (with `-d`, the change over the sample). A row is `name.pid,in,out,`: the
/// two numbers are taken from the right, so a name containing commas survives, and the pid
/// after the last dot, so a name containing dots ("python3.12", "2.1.337") does too. Rows
/// that don't fit are skipped.
enum NettopParser {
    private static let headerPrefix = ",bytes_in"

    /// The processes in nettop's raw output. A name cut inside a character isn't valid UTF-8;
    /// only that character is replaced, so the other rows still count.
    static func parse(_ data: Data, seconds: Double) -> [ProcessTraffic] {
        // swiftlint:disable:next optional_data_string_conversion
        parse(String(decoding: data, as: UTF8.self), seconds: seconds)
    }

    /// The processes in the last sample of `text`, with bytes turned into rates over `seconds`.
    static func parse(_ text: String, seconds: Double) -> [ProcessTraffic] {
        guard seconds > 0 else { return [] }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        let lastHeader = lines.lastIndex { $0.hasPrefix(headerPrefix) }
        let rows = lastHeader.map { lines[lines.index(after: $0)...] } ?? lines[...]
        return rows.compactMap { row(String($0), seconds: seconds) }
    }

    private static func row(_ line: String, seconds: Double) -> ProcessTraffic? {
        var fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        while fields.last?.isEmpty == true { fields.removeLast() }
        guard fields.count >= 3, let sent = UInt64(fields.removeLast()), let received = UInt64(fields.removeLast())
        else { return nil }
        let label = fields.joined(separator: ",")
        guard let dot = label.lastIndex(of: "."), let pid = Int32(label[label.index(after: dot)...]), pid > 0
        else { return nil }
        let name = label[..<dot].trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        return ProcessTraffic(
            pid: pid, name: name, download: Double(received) / seconds, upload: Double(sent) / seconds)
    }

}

/// One sample of every process's traffic.
struct ProcessTrafficSample: Sendable {
    let processes: [ProcessTraffic]
    let owners: ProcessOwners

    /// The `limit` processes moving the most data, or apps with their helpers when
    /// `groupsByApp` is on, busiest first; idle ones are left out.
    func top(limit: Int, groupsByApp: Bool) -> [ProcessListRow<TrafficRates>] {
        let busy = processes.filter { $0.rates.total > 0 }.map {
            ProcessSample(pid: $0.pid, name: $0.name, value: $0.rates)
        }
        return owners.rows(for: busy, byApp: groupsByApp, limit: limit, adding: +, rankedBy: \.total)
    }
}
