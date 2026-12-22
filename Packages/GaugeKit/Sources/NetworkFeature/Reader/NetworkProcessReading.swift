import Foundation
import SystemKit

/// One process's network traffic over a sample.
struct ProcessTraffic: Equatable, Sendable, Identifiable {
    /// The process identifier.
    let pid: Int32
    /// The process name as nettop reports it (cut to 15 characters by the kernel).
    let name: String
    /// Bytes received per second.
    let download: Double
    /// Bytes sent per second.
    let upload: Double

    var id: Int32 { pid }
    /// Both directions together, for ranking.
    var total: Double { download + upload }
}

/// Reads each process's current network traffic. The app runs `nettop`; tests use a fake.
protocol NetworkProcessReading: Sendable {
    /// Every process's traffic over a short sample. May take about a second.
    func read() async throws -> [ProcessTraffic]
}

/// Runs `nettop` through ``NetworkProcessReport`` and parses its CSV.
struct SystemNetworkProcessReader: NetworkProcessReading {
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

    /// The `limit` processes moving the most data, busiest first; idle ones are left out.
    static func top(_ processes: [ProcessTraffic], limit: Int) -> [ProcessTraffic] {
        Array(processes.filter { $0.total > 0 }.sorted { $0.total > $1.total }.prefix(limit))
    }
}
