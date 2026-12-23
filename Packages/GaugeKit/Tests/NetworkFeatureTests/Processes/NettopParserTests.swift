import Foundation
import Testing

@testable import NetworkFeature

/// nettop output as recorded on a Mac (December 2026, macOS 27.2): a cumulative sample, then
/// the change over one second. Names are cut to 15 characters by the kernel.
private let recorded = """
    ,bytes_in,bytes_out,
    apsd.387,3718220,489001,
    mDNSResponder.468,63365540,15165362,
    Google Chrome H.43281,23129685,380101,
    ,bytes_in,bytes_out,
    apsd.387,0,0,
    mDNSResponder.468,1200,300,
    Google Chrome H.43281,52000,4100,
    python3.12.56858,4614,2595,
    2.1.340.6122,2105,29830,
    GitHub Desktop .91881,0,0,
    """

@Suite struct NettopParserTests {
    /// The kernel cuts names at a byte count, which can split a character.
    @Test func aNameCutInsideACharacterKeepsEveryRow() {
        var data = Data(",bytes_in,bytes_out,\nCaf".utf8)
        data.append(0xC3)  // the first of the two bytes of "é"
        data.append(Data(".42,10,20,\napsd.387,5,6,\n".utf8))
        let processes = NettopParser.parse(data, seconds: 1)
        #expect(processes.map(\.pid) == [42, 387])
        #expect(processes.first?.name == "Caf\u{FFFD}")
    }

    @Test func readsTheLastSampleOnly() {
        let processes = NettopParser.parse(recorded, seconds: 1)
        #expect(processes.count == 6)
        #expect(processes.first == ProcessTraffic(pid: 387, name: "apsd", download: 0, upload: 0))
    }

    @Test func splitsThePidAfterTheLastDot() {
        let processes = NettopParser.parse(recorded, seconds: 1)
        #expect(processes.contains(ProcessTraffic(pid: 56858, name: "python3.12", download: 4614, upload: 2595)))
        #expect(processes.contains(ProcessTraffic(pid: 6122, name: "2.1.340", download: 2105, upload: 29830)))
        #expect(processes.contains { $0.pid == 91881 && $0.name == "GitHub Desktop" })
    }

    @Test func keepsCommasInNames() {
        let processes = NettopParser.parse(",bytes_in,bytes_out,\nHello, World.42,10,20,\n", seconds: 1)
        #expect(processes == [ProcessTraffic(pid: 42, name: "Hello, World", download: 10, upload: 20)])
    }

    @Test func turnsBytesIntoRatesOverTheSample() {
        let processes = NettopParser.parse(",bytes_in,bytes_out,\napsd.387,2000,1000,\n", seconds: 2)
        #expect(processes == [ProcessTraffic(pid: 387, name: "apsd", download: 1000, upload: 500)])
    }

    @Test(arguments: [
        "", "garbage", ",bytes_in,bytes_out,\nnopid,1,2,", ",bytes_in,bytes_out,\napsd.x,1,2,",
        ",bytes_in,bytes_out,\napsd.387,a,2,", ",bytes_in,bytes_out,\n.387,1,2,", ",bytes_in,bytes_out,\napsd.0,1,2,",
    ])
    func skipsRowsThatDontFit(text: String) {
        #expect(NettopParser.parse(text, seconds: 1).isEmpty)
    }

    @Test func topListsTheBusiestFiveAndLeavesIdleOnesOut() {
        let sample = ProcessTrafficSample(processes: NettopParser.parse(recorded, seconds: 1), owners: .none)
        let top = sample.top(limit: 5, groupsByApp: true)
        #expect(top.map(\.subject.name) == ["Google Chrome H", "2.1.340", "python3.12", "mDNSResponder"])
    }
}
