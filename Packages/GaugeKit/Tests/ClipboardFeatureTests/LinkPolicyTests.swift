import Foundation
import Testing
import os

@testable import ClipboardFeature

/// Pins which links are opened for a preview. Names are only looked up in the closures here.
@Suite struct LinkPolicyTests {
    /// What the policy makes of `address`, and the hosts it asked for on the way.
    private func ask(
        _ address: String, isPicture: Bool = false, addresses: [String] = ["8.8.8.8", "2606:4700::1111"]
    ) async throws -> (answer: LinkPolicy.Answer, asked: [String]) {
        let asked = OSAllocatedUnfairLock<[String]>(initialState: [])
        let policy = LinkPolicy { host in
            asked.withLock { $0.append(host) }
            return addresses
        }
        let url = try #require(URL(string: address))
        let answer = await isPicture ? policy.allowedPicture(url) : policy.allowed(url)
        return (answer, asked.withLock { $0 })
    }

    private func allowed(_ address: String) throws -> LinkPolicy.Answer {
        .allowed(try #require(URL(string: address)))
    }

    /// Whether `address` is refused before anybody is asked where it is.
    private func isRefused(_ address: String, isPicture: Bool = false) async throws -> Bool {
        let result = try await ask(address, isPicture: isPicture)
        return result.answer == .refused && result.asked.isEmpty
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
        #expect(try await ask(address).answer == allowed(address))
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
        #expect(try await ask(address).answer == allowed(expected))
        #expect(try await ask(address, isPicture: true).answer == allowed(expected))
    }

    /// None of these may even be looked up: that alone tells a name to others.
    @Test(arguments: [
        // Scheme
        "ftp://a.com/", "file:///etc/hosts", "javascript:alert(1)", "data:text/html,x", "mailto:a@a.com", "a.com/x",
        "https:a.com", "https:///a.com",
        // User, password and port
        "https://user@a.com/", "https://user:word@a.com/", "https://:word@a.com/", "https://@a.com/",
        "https://a.com\\@b.com/", "https://a.com:80/", "http://a.com:80/", "https://a.com:8443/", "https://a.com:0/",
        "https://a.com:99999999999999999999/", "https://a.com:99999999999999999999443/", "https://a.com:65979/",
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
        #expect(try await isRefused(address))
        #expect(try await isRefused(address, isPicture: true))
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
                #expect(try await isRefused("https://a.com/\(path)\(segment)\(end)"), "\(path)\(segment)\(end)")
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
            #expect(try await isRefused("https://a.com/?\(query)"), "\(query)")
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
        #expect(try await isRefused("https://a.com/?\(query)"))
    }

    @Test func refusesAnEndlessAddress() async throws {
        for part in ["a", "%25", "/", "&", ";", "=", ".", "a1"] {
            let long = String(repeating: part, count: 200_000 / part.utf8.count)
            #expect(try await isRefused("https://a.com/?q=\(long)"))
        }
    }

    /// The longest address that is looked at may take four times as long as one of a quarter, not sixteen times.
    @Test(
        .serialized,
        arguments: [
            "a", "%25", "%2525", "/", "&", ";", "=", ".", "a1", "a-", "aB", "a1b2-", "/login%CC%81", "sign", "my",
            "&a=b",
            "%CC%81", "reset+", "login.",
        ])
    func aLongAddressIsCheckedSoon(_ part: String) {
        expectLinearTime(small: 2_000, large: 8_000) { size in
            let text = String(repeating: part, count: size / part.utf8.count)
            _ = LinkWords.allow(host: "a.com", path: "/" + text, query: "")
            _ = LinkWords.allow(host: "a.com", path: "", query: text)
            _ = LinkWords.allow(host: "a.com", path: "", query: "r=" + text)
        }
    }

    @Test(arguments: [
        ["8.8.8.8", "10.0.0.1"], ["10.0.0.1", "8.8.8.8"], ["2606:4700::1111", "fe80::1%en0"], ["nonsense"], [""],
    ])
    func refusesByAddress(_ addresses: [String]) async throws {
        for isPicture in [false, true] {
            let result = try await ask("https://A.com./x", isPicture: isPicture, addresses: addresses)
            #expect(result.answer == .refused && result.asked == ["a.com"])
        }
    }

    /// It can be tried again, unlike one that is refused.
    @Test func aHostWithoutAddressesIsUnresolved() async throws {
        #expect(try await ask("https://a.com/x", addresses: []).answer == .unresolved)
        #expect(try await ask("https://a.com/x", isPicture: true, addresses: []).answer == .unresolved)
        #expect(try await ask("https://a.com/login", addresses: []).answer == .refused)
    }

    @Test(arguments: [
        "https://a.com/x.png?sig=abc&token=1", "https://a.com/login/x.png?s=a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6",
        "https://accounts.a.com/550e8400-e29b-41d4-a716-446655440000.png",
    ])
    func aPictureMayBeSigned(_ address: String) async throws {
        #expect(try await ask(address, isPicture: true).answer == allowed(address))
        #expect(try await isRefused(address))
    }

    @Test(arguments: [
        "login", "signin", "auth", "sso", "oauth", "accounts", "LOGIN", "sign-in", "x.login", "login.x", "%6Cogin",
        "accounts.x.y",
    ])
    func refusesByPartOfTheHost(_ part: String) async throws {
        #expect(try await isRefused("https://\(part).a.com/"))
    }

    // MARK: Look-alikes

    /// Article titles of many kinds, as sites write them in their addresses.
    @Test(arguments: [
        "10-best-things-to-do-in-paris-in-2024-with-5-kids", "10_best_things_to_do_in_paris_in_2024_with_5_kids",
        "10.best.things.to.do.in.paris.in.2024.with.5.kids", "iphone15-vs-galaxy-s24-ultra-vs-pixel8-pro-camera-test",
        "2026-12-31-the-100-best-films-of-the-last-25-years.html", "covid19-und-die-5-wichtigsten-fragen-zu-2g-und-3g",
        "donaudampfschifffahrtsgesellschaftskapitaen2026", "AbstractSingletonProxyFactoryBeanConfiguration.html",
        "Die-10-schönsten-Städte-für-3-Tage-im-Jahr-2026", "les-10-meilleures-idées-de-2026-pour-les-5-à-7-ans",
        "los-10-mejores-años-de-españa-en-3-minutos", "2026年12月31日の天気と3つの大切なお知らせを10分で読む",
        "पेरिस-में-करने-के-लिए-10-सबसे-अच्छी-चीजें-2026-में-5-बच्चों-के-साथ",
        "10-лучших-мест-в-париже-в-2026-году-с-5-детьми", "12345678901234567890123456789012345678901234567890",
        "login-design-ideas", "password-manager", "how-to-sign-in-to-your-account", "the-magic-of-christmas", "joining",
        "authentic", "resettlement", "deleted-scenes", "tokenomics", "a%20b,c", "x:y", "my-account", "email",
        "your-user-address",
    ])
    func opensTitles(_ title: String) async throws {
        let url = try #require(URL(string: "https://a.com/news/\(title)/2"))
        #expect(await LinkPolicy { _ in ["8.8.8.8"] }.allowed(url) == .allowed(url))
    }

    // MARK: Found in review

    /// A mark that joins the sign before it must not hide that sign.
    @Test(arguments: [
        "login/%CC%81abc", "reset/%CC%81abc", "x/reset/%EF%B8%8F1", "login%2F%CC%81a", "?next=/login/%CC%81a",
        "login.%CC%81php", "%CC%81login", "login%CC%81", "logi%CC%81n", "lo%E2%80%8Dgin", "login;%CC%81x",
        "x%5C%CC%81login",
        "?a=1&%CC%81code=1", "?code=%CC%811", "?a=1;%CC%81code=1", "?a=b?%CC%81code=1", "?u=https:/%CC%81/b.com/login",
        "?u=https://b.com/login/%CC%81", "?x=%CC%81a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6", "token=%CC%81a", "login%0D%0A",
    ])
    func marksHideNothing(_ rest: String) async throws {
        #expect(try await isRefused("https://a.com/\(rest)"))
    }

    @Test(arguments: [
        "inviteId", "keyId", "authId", "codeId", "otpValue", "verifyId", "resetId", "PHPSESSID", "sessid", "sess",
        "codes",
        "keys", "OTPValue", "KEYId", "keyid", "inviteid", "APIKey", "kEy", "verifyEmail", "code_challenge", "x-code-id",
    ])
    func splitsNamesIntoWords(_ name: String) async throws {
        #expect(try await isRefused("https://a.com/?\(name)=1"))
    }

    @Test(arguments: [
        "codec", "keyword", "monkeys", "author", "videoCodec", "keywordId", "paid", "valid", "userId", "design",
        "resetting",
        "pageKeywords",
    ])
    func ordinaryNamesPass(_ name: String) async throws {
        let address = "https://a.com/?\(name)=1"
        #expect(try await ask(address).answer == allowed(address))
    }

    @Test(arguments: [
        "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6", "My-Page-a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6",
        "550e8400-e29b-41d4-a716-446655440000",
        "story-550E8400-E29B-41D4-A716-446655440000.html", "%7B11111111-1111-1111-1111-111111111111%7D",
        "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6.html", "kJ7hGfD3sAqWeRtYuIoPzXcV9bNmLkJhGfDs",
        "%61%31b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6",
        // Base64 as it is written in addresses, where hyphens and underscores are digits.
        "Zm9vYmFy_MTIzYmF6-cXV1eDQ1Njc4OTAx",
    ])
    func refusesRandomPartsOfAPath(_ segment: String) async throws {
        #expect(try await isRefused("https://a.com/x/\(segment)"))
        #expect(try await isRefused("https://a.com/\(segment)/edit"))
    }

    @Test(arguments: [
        "verify-email-address", "confirm-account", "password-reset-confirm", "login-link", "reset-my-password",
        "confirm_signup", "verifyYourEmail", "sign-in-with-email", "login,abc", "login:abc", "token:abc", "login%23abc",
        "login%3Fa", "user.login", "account.confirm.php", "change-your-password", "wp-login.php",
    ])
    func refusesWordsWithFillers(_ segment: String) async throws {
        #expect(try await isRefused("https://a.com/\(segment)"))
    }

    @Test(arguments: [
        "action=unsubscribe", "action=reset-password", "do=login.php", "a=1&mode=verifyEmail", "x=a=login",
    ])
    func refusesWordsAsValues(_ query: String) async throws {
        #expect(try await isRefused("https://a.com/?\(query)"))
    }

    @Test(arguments: [
        "q=how+to+reset+a+router", "q=login%3A%20how%20does%20it%20work", "sort=new", "tab=account", "q=magical",
    ])
    func opensOrdinaryValues(_ query: String) async throws {
        let address = "https://a.com/?\(query)"
        #expect(try await ask(address).answer == allowed(address))
    }
}
