import Testing

@testable import ClipboardFeature

/// Pins what is taken for a secret, and the ordinary texts that look a little like one. All are made up.
@Suite struct SecretFinderTests {
    @Test(arguments: [
        "4111 1111 1111 1111", "4111-1111-1111-1111", "-----BEGIN OPENSSH PRIVATE KEY-----\nabc",
        "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2lnbmF0dXJl", "ghp_" + String(repeating: "a1B2", count: 9),
        "AKIAIOSFODNN7EXAMPLE", "xK9mQ2vL8pR4", "T7#kLp9!vQ2z",
    ])
    func isSecret(_ text: String) {
        #expect(SecretFinder.looksSecret(text))
        #expect(SecretFinder.looksSecret(" \(text)\n"))
    }

    /// As pages, documents and other programs write them.
    @Test(arguments: [
        "4111\u{A0}1111\u{A0}1111\u{A0}1111", "4111\u{202F}1111\u{202F}1111\u{202F}1111", "4111  1111  1111  1111",
        "4111\u{2011}1111\u{2011}1111\u{2011}1111", "4111 1111 1111 1111\0", "xK9mQ2vL8pR4\0", "xK9mQ2vL8pR4\n\0",
        "AKIAIOSFODNN7EXAMPLE\0", "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2lnbmF0dXJl\0",
        "eyJhbGciOiJSU0EifQ.a2V5.aXY.dGV4dA.dGFn", "eyJhbGciOiJkaXIifQ..aXY.dGV4dA.dGFn",
        "---- BEGIN SSH2 ENCRYPTED PRIVATE KEY ----\nabc", "PuTTY-User-Key-File-3: ssh-ed25519\nabc",
    ])
    func isSecretInAnotherForm(_ text: String) { #expect(SecretFinder.looksSecret(text)) }

    @Test(arguments: [
        "4111  1111  1111  1112", "eyJhbGciOiJSU0EifQ.a2V5.aXY.dGV4dA", "---- BEGIN SSH2 PUBLIC KEY ----\nabc",
        "It starts with PuTTY-User-Key-File- and a number",
    ])
    func isNotSecretInAnotherForm(_ text: String) { #expect(!SecretFinder.looksSecret(text)) }

    @Test(arguments: [
        "4111 1111 1111 1112", "StatusBarController.tool", "StatusBarController2", "makeClipboard()",
        "a_B3_cdefghijk", "IMG_2041.HEIC", "Report2027Final.pdf", "/Users/me/Xk9mQ2vL8", "me9@Example.com",
        "https://a.com/xK9mQ2vL8pR4", "550E8400-e29b-41d4-a716-446655440000",
        "d0f6757a9c1b2e3f4a5b6c7d8e9f0a1b2c3d4e5f", "MacBookPro2027", "legacyLoader.x86_64", "00-81-2A-9C-7C-09",
        "UInt64(index", "Donaudampfschifffahrt", "+49 170 1234567",
    ])
    func isNotSecret(_ text: String) { #expect(!SecretFinder.looksSecret(text)) }

    /// Each has both cases and digits that change often enough, so only what it is saves it.
    @Test(arguments: [
        "HTTPS://a.com/xK9mQ2vL8pR4", "a1B2c3D4e5@q4.de", "~/xK9mQ2vL8pR4", "./xK9mQ2vL8pR4", "../xK9mQ2vL8pR4",
        #"C:\xK9mQ2vL8pR4"#, "src/xK9mQ2vL8pR4@2x", "xK9mQ2vL8pR4.pdf", "AppIcon60x60@2x.png", "x1Y2z3.a4B5c6.d7E8",
        "x1Y2_z3A4_b5C6", "550E8400-e29b-41D4-a716-446655440000", "d0F6757a9C1b2E3f", "0xd0F6757a9C1b2E3f",
        "0a:1B:2c:3D:4e:5F", "x1Y2z3::a4B5c6", "x1Y2z3->a4B5c6", "x1Y2z3A4b5()", "$0.x1Y2z3A4b5+", "a+0xF1e2D3c4B5+",
        "x1Y2z3(a4B5c6:", "x1Y2+abc.def+Z3", "iPhone17とMac4台とiPad2台",
    ])
    func aLookalikeIsNotSecret(_ text: String) { #expect(!SecretFinder.looksSecret(text)) }

    @Test func aSecretAmongOtherWordsIsOnlyFoundInAPrivateKey() {
        #expect(!SecretFinder.looksSecret("the code is xK9mQ2vL8pR4"))
        #expect(!SecretFinder.looksSecret("card 4111 1111 1111 1111"))
        #expect(SecretFinder.looksSecret("here:\n-----BEGIN PRIVATE KEY-----\nabc"))
        #expect(SecretFinder.looksSecret("-----BEGIN PGP PRIVATE KEY BLOCK-----"))
        #expect(!SecretFinder.looksSecret("-----BEGIN PUBLIC KEY-----\nabc"))
        #expect(!SecretFinder.looksSecret("How to keep a PRIVATE KEY safe"))
    }

    @Test(arguments: [
        "ghp_", "gho_", "github_pat_", "glpat-", "sk-", "sk_live_", "rk_live_", "xoxb-", "xoxp-", "AKIA", "ASIA",
        "AIza", "npm_",
    ])
    func aKeyIsKnownByItsStartFrom20Characters(_ start: String) {
        let key = start + String(repeating: "x", count: 20 - start.count)
        #expect(SecretFinder.looksSecret(key))
        #expect(!SecretFinder.looksSecret(String(key.dropLast())))
        #expect(!SecretFinder.looksSecret(key + " and more"))
    }

    /// The kind of character changes once in four, not counting a capital before a small letter.
    @Test func itTakesAChangeForEveryFourCharacters() {
        #expect(SecretFinder.looksSecret("abcdE1fghijk"))  // d-E, E-1 and 1-f in 12
        #expect(!SecretFinder.looksSecret("abcdE1fghijkl"))
        #expect(!SecretFinder.looksSecret("abcdEfghijk1"))
        #expect(SecretFinder.looksSecret("abcd#E1fghijk"))
        #expect(!SecretFinder.looksSecret("XK9MQ2VL8PR4") && !SecretFinder.looksSecret("xk9mq2vl8pr4"))
    }

    @Test(arguments: [(12, 80), (20, 90)])
    func mostRandomPasswordsAreFound(_ length: Int, _ percent: Int) {
        var generator = Seeded()
        let characters = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        let found = (0..<2000).count { _ in
            let password = (0..<length).compactMap { _ in characters.randomElement(using: &generator) }
            return SecretFinder.looksSecret(String(password))
        }
        #expect(found * 100 >= percent * 2000)
    }

    @Test func aWordHas12To64Characters() {
        #expect(!SecretFinder.looksSecret("xK9mQ2vL8pR"))
        let long = String(repeating: "xK9mQ2vL", count: 8)
        #expect(SecretFinder.looksSecret(long))
        #expect(!SecretFinder.looksSecret(long + "x"))
    }

    @Test func aCardNumberHas13To19Digits() {
        #expect(SecretFinder.looksSecret("4222222222222"))
        #expect(!SecretFinder.looksSecret("42 4242424242"))
        #expect(SecretFinder.looksSecret("6304000000000000000"))
        #expect(!SecretFinder.looksSecret("63040000000000000000"))
    }
}

/// The same numbers in every run (SplitMix64).
private struct Seeded: RandomNumberGenerator {
    private var state: UInt64 = 2027

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
