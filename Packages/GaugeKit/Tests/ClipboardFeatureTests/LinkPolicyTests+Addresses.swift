import Foundation
import Testing

@testable import ClipboardFeature

/// Addresses, and how they are looked up.
extension LinkPolicyTests {
    // MARK: Addresses

    @Test(arguments: [
        "10.0.0.1", "172.16.0.1", "172.31.255.255", "192.168.1.1", "127.0.0.1", "169.254.1.1", "169.254.169.254",
        "100.64.0.1", "100.127.255.255", "0.0.0.0", "192.0.0.1", "192.0.2.1", "192.88.99.1", "198.18.0.1",
        "198.19.255.255", "198.51.100.1", "203.0.113.1", "224.0.0.1", "239.1.1.1", "240.0.0.1", "255.255.255.255",
        // The same in other spellings. The last is private if its first number is read as a decimal one.
        "2130706433", "0x7f000001", "0x7f.1", "127.1", "0177.0.0.1", "10.1", "192.168.257", "010.8.8.8",
        "::", "::1", "0:0:0:0:0:0:0:1", "fe80::1", "fe80::1%en0", "fec0::1", "fc00::1", "fd00::1", "ff02::1",
        "::ffff:10.0.0.1", "::ffff:a00:1", "::ffff:127.0.0.1", "::10.0.0.1", "::8.8.8.8", "::ffff:0:8.8.8.8",
        "64:ff9b::10.0.0.1", "64:ff9b::7f00:1", "64:ff9b:1::808:808", "2002:a00:1::1", "2002:7f00:1::",
        "2001::1", "2001:0:808:808::1", "2001:10::1", "2001:20::1", "2001:db8::1", "3fff::1", "3ffe::1", "5f00::1",
        "100::1", "4000::1", "2606:4700::5efe:10.0.0.1", "2606:4700::200:5efe:a00:1",
        // What can't be read.
        "", " ", "a.com", "8.8.8.8 ", "8.8.8.8 x", "8.8.8.8\n", "8.8.8.8.", "256.1.1.1", "1.2.3.4.5", "08.1.1.1",
        "[2606:4700::1111]", "2606:4700::1111%en0", "2606:4700:::1", "8.8.8.8\0", "\u{ff18}.8.8.8",
    ])
    func isPrivate(_ address: String) {
        #expect(LinkPolicy.isPrivate(address))
    }

    @Test(arguments: [
        "8.8.8.8", "172.32.0.1", "172.15.0.1", "2606:4700::1111", "1.1.1.1", "9.255.255.255", "11.0.0.1", "100.63.0.1",
        "100.128.0.1", "126.0.0.1", "128.0.0.1", "169.253.0.1", "192.0.1.1", "192.167.1.1", "192.169.1.1", "198.17.0.1",
        "198.20.0.1", "223.255.255.255", "134744072", "0x08080808", "::ffff:8.8.8.8", "64:ff9b::8.8.8.8",
        "2002:808:808::1", "2001:200::1", "2001:4860:4860::8888", "2a00:1450:4001::200e", "2620:fe::fe",
    ])
    func isPublic(_ address: String) {
        #expect(!LinkPolicy.isPrivate(address))
    }

    // MARK: Looking up names

    @Test(arguments: ["localhost", "127.0.0.1", "::1"])
    func looksUpThisMac(_ host: String) async {
        let addresses = await HostLookup.addresses(of: host, limit: .seconds(60))
        #expect(!addresses.isEmpty)
        #expect(Set(addresses).isSubset(of: ["127.0.0.1", "::1", "fe80::1%lo0"]))
    }

    @Test func looksUpOffTheMainThread() async {
        let addresses = await HostLookup.addresses(of: "a.com", limit: .seconds(60)) { host in
            [host, "\(Thread.isMainThread)"]
        }
        #expect(addresses == ["a.com", "false"])
    }

    @Test func aSlowLookupEndsInTime() async {
        let release = DispatchSemaphore(value: 0)
        let start = ContinuousClock.now
        let addresses = await HostLookup.addresses(of: "a.com", limit: .milliseconds(50)) { _ in
            _ = release.wait(timeout: .now() + 60)
            return ["8.8.8.8"]
        }
        #expect(addresses.isEmpty)
        #expect(ContinuousClock.now - start < .seconds(30))
        // Its late answer must do no harm.
        release.signal()
    }

    /// Each holds a thread for as long as it hangs, and there are only four.
    @Test func moreLookupsThanThreadsEndInTime() async {
        let release = DispatchSemaphore(value: 0)
        let ended = await withTaskGroup(of: [String].self) { group in
            for _ in 0..<12 {
                group.addTask {
                    await HostLookup.addresses(of: "a.com", limit: .milliseconds(200)) { _ in
                        _ = release.wait(timeout: .now() + 60)
                        return ["8.8.8.8"]
                    }
                }
            }
            return await group.reduce(into: 0) { count, addresses in count += addresses.isEmpty ? 1 : 0 }
        }
        #expect(ended == 12)
        for _ in 0..<12 { release.signal() }
        // Those that never began don't start afterwards, and the next one has its turn.
        #expect(await HostLookup.addresses(of: "b.com", limit: .seconds(60)) { [$0] } == ["b.com"])
    }

    @Test func aCancelledLookupEnds() async {
        let release = DispatchSemaphore(value: 0)
        let task = Task {
            await HostLookup.addresses(of: "a.com", limit: .seconds(50)) { _ in
                _ = release.wait(timeout: .now() + 60)
                return ["8.8.8.8"]
            }
        }
        task.cancel()
        let start = ContinuousClock.now
        #expect(await task.value.isEmpty)
        #expect(ContinuousClock.now - start < .seconds(30))
        release.signal()
    }
}
