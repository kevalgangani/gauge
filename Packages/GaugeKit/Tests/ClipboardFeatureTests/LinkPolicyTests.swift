import Foundation
import Testing
import os

@testable import ClipboardFeature

/// Pins which links are opened for a preview. Names are only looked up in the closures here.
@Suite struct LinkPolicyTests {
    /// What the policy makes of `address`, and the hosts it asked for on the way.
    private func ask(
        _ address: String, addresses: [String] = ["8.8.8.8", "2606:4700::1111"]
    ) async throws -> (allowed: String?, asked: [String]) {
        let asked = OSAllocatedUnfairLock<[String]>(initialState: [])
        let policy = LinkPolicy { host in
            asked.withLock { $0.append(host) }
            return addresses
        }
        let url = try #require(URL(string: address))
        let allowed = await policy.allowed(url)?.absoluteString
        return (allowed, asked.withLock { $0 })
    }

    @Test(arguments: [
        "https://a.com/blog/how-to-reset-a-router", "https://a.com/login-design-ideas", "https://a.com/?codec=h264",
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ", "https://a.com", "https://a.com/", "https://a.com?x=1",
        "https://a.com/authors/magical/confirmed", "https://a.com/?author=x&monkeys=2&page=3",
        "https://a.com/a%20b/%C3%A4?q=a%20b&&x=%5B1%5D", "https://a.com/100%25", "https://a.com/%E9",
        "https://localhost.com/", "https://local.a.com/", "https://10.a.com/", "https://test.dev/", "https://a_b.com/",
        // Long, but words, or one kind of sign, or too few changes, or only 31.
        "https://a.com/?q=how%20to%20cook%2012%20eggs%20in%203%20minutes%20for%204%20people%20at%20home",
        "https://a.com/?q=how+to+cook+12+eggs+in+3+minutes+for+4+people+at+home",
        "https://a.com/?slug=my-5-tips-for-the-very-best-hikes-and-more",
        "https://a.com/?id=12345678901234567890123456789012345", "https://a.com/?id=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa12",
        "https://a.com/?id=a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d",
        "https://a.com/?q=%E5%A4%A9%E6%B0%971%E6%9C%882%E6%97%A53%E6%99%824%E5%88%86",
        // A page elsewhere as a value is no reason by itself.
        "https://a.com/?url=https%3A%2F%2Fb.com%2Fimages%2F2026%2F12%2F31%2Fa-picture-of-a-cat.jpg&w=1200",
        "https://a.com/?u=https%3A%2F%2Fb.com%2Fnews%3Fid%3D1",
    ])
    func opensOrdinaryLinks(_ address: String) async throws {
        #expect(try await ask(address).allowed == address)
    }

    @Test(arguments: [
        ("http://a.com/x", "https://a.com/x"), ("HTTP://A.com/X", "https://a.com/X"),
        ("http://a.com:443/", "https://a.com/"), ("https://a.com:443/x?y=1", "https://a.com/x?y=1"),
        ("https://a.com:/x", "https://a.com/x"), ("https://a.com./x", "https://a.com/x"),
        ("https://%61.com/", "https://a.com/"), ("https://m\u{fc}nchen.de/", "https://xn--mnchen-3ya.de/"),
        // A site never gets to see this part, but a page that runs could.
        ("https://a.com/x#token=1", "https://a.com/x"),
    ])
    func givesTheAddressToAsk(_ address: String, _ expected: String) async throws {
        #expect(try await ask(address).allowed == expected)
    }

    /// None of these may even be looked up: that alone tells a name to others.
    @Test(arguments: [
        // Scheme
        "ftp://a.com/", "file:///etc/hosts", "javascript:alert(1)", "data:text/html,x", "mailto:a@a.com", "a.com/x",
        "https:a.com", "https:///a.com",
        // User, password and port
        "https://user@a.com/", "https://user:word@a.com/", "https://:word@a.com/", "https://@a.com/",
        "https://a.com\\@b.com/", "https://a.com:80/", "http://a.com:80/", "https://a.com:8443/", "https://a.com:0/",
        // Hosts
        "https://8.8.8.8/", "https://[2606:4700::1111]/", "https://2130706433/", "https://0x7f.1/", "https://127.1/",
        "https://0177.0.0.1/", "https://8.8.8.8./", "https://a.com.0x7f/", "https://%31%32%37.0.0.1/",
        "https://\u{ff11}\u{ff12}\u{ff17}.\u{ff10}.\u{ff10}.\u{ff11}/", "https://127\u{3002}0\u{3002}0\u{3002}1/",
        "https://localhost/", "https://LOCALHOST./", "https://%6cocalhost/", "https://app.localhost/",
        "https://router/", "https://com/", "https://mac.local/", "https://MAC.Local./", "https://mac.loca%6c/",
        "https://a.internal/", "https://a.lan/", "https://a.home.arpa/", "https://a.test/", "https://a.corp/",
        "https://a..com/", "https://.a.com/", "https://a.com../", "https://a%00.com/", "https://a.com%2f.b.de/",
        "https://a.com%40b.com/",
    ])
    func refusesByHost(_ address: String) async throws {
        let result = try await ask(address)
        #expect(result.allowed == nil && result.asked.isEmpty)
    }

    @Test(arguments: [
        "login", "signin", "auth", "oauth", "reset", "verify", "confirm", "activate", "invite", "unsubscribe", "magic",
        "LOGIN", "sign-in", "sign_in", "Log-In", "reset-password", "password_reset", "forgot-password", "verify-email",
        "magic-link", "oauth2", "login.php", "login;x=1", "%6Cogin", "%256cogin", "%25256cogin", "x%2Flogin%2Fy",
        "x%5clogin", "lo%0Agin", "login%20", "%EF%BD%8Cogin", "token=abc", "x;jsessionid=1", "%2525252525256cogin",
    ])
    func refusesByPath(_ segment: String) async throws {
        for path in ["", "x/"] {
            for end in ["", "/", "/abc?d=1"] {
                let result = try await ask("https://a.com/\(path)\(segment)\(end)")
                #expect(result.allowed == nil && result.asked.isEmpty, "\(path)\(segment)\(end)")
            }
        }
    }

    @Test(arguments: [
        "token", "code", "key", "otp", "sig", "signature", "session", "password", "X-Amz-Signature", "TOKEN", "Code",
        "access_token", "accessToken", "authtoken", "api_key", "apikey", "oobCode", "sessionid", "user%5Btoken%5D",
        "to%6ben", "to%256ben", "code2", "confirm", "invite", "%EF%BD%94oken",
    ])
    func refusesByNameOfAQueryItem(_ name: String) async throws {
        for query in ["\(name)=1", "a=1&\(name)=1", name, "\(name)=", "a=1;\(name)=1", "a=1%26\(name)=1"] {
            let result = try await ask("https://a.com/?\(query)")
            #expect(result.allowed == nil && result.asked.isEmpty, "\(query)")
        }
    }

    @Test(arguments: [
        // Hexadecimal, a UUID, Base64 in both spellings, and without a name.
        "x=a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6", "x=550e8400-e29b-41d4-a716-446655440000",
        "x=Zm9vYmFyMTIz+GJhei9xdXV4NDU2/Nzg5MA==", "x=Zm9vYmFyMTIz%2BGJhei9xdXV4NDU2%2FNzg5MA%3D%3D",
        "x=ABCD-1234-EFGH-5678-IJKL-9012-MNOP-3456", "x=Zm9vYmFy_MTIzYmF6-cXV1eDQ1Njc4OTAx",
        "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6",
        "x=%61%31b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6", "x=kJhGfDsAqWeRtYuIoPzXcVbNmLkJhGfDs",
        "u=https%3A%2F%2Fb.com%2Fx%3Ftoken%3D1", "u=https%3A%2F%2Fb.com%2Freset%2F1", "next=/login",
        "u=https%253A%252F%252Fb.com%252Freset%252F1",
    ])
    func refusesByValueOfAQueryItem(_ query: String) async throws {
        let result = try await ask("https://a.com/?\(query)")
        #expect(result.allowed == nil && result.asked.isEmpty)
    }

    @Test func refusesAnEndlessAddressSoon() async throws {
        let start = ContinuousClock.now
        for part in ["a", "%25", "/", "&", ";", "=", ".", "a1"] {
            let long = String(repeating: part, count: 2_000_000 / part.utf8.count)
            #expect(try await ask("https://a.com/?q=\(long)").allowed == nil)
        }
        #expect(ContinuousClock.now - start < .seconds(60))
    }

    @Test(arguments: [
        ["8.8.8.8", "10.0.0.1"], ["10.0.0.1", "8.8.8.8"], ["2606:4700::1111", "fe80::1%en0"], [], ["nonsense"], [""],
    ])
    func refusesByAddress(_ addresses: [String]) async throws {
        let result = try await ask("https://A.com./x", addresses: addresses)
        #expect(result.allowed == nil)
        #expect(result.asked == ["a.com"])
    }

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
