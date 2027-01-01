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

    @Test(arguments: [
        "4111 1111 1111 1112", "StatusBarController.tool", "StatusBarController2", "makeClipboard()",
        "a_B3_cdefghijk", "IMG_2041.HEIC", "Report2027Final.pdf", "/Users/me/Xk9mQ2vL8", "me9@Example.com",
        "https://a.com/xK9mQ2vL8pR4", "550E8400-e29b-41d4-a716-446655440000",
        "d0f6757a9c1b2e3f4a5b6c7d8e9f0a1b2c3d4e5f", "MacBookPro2027", "Donaudampfschifffahrt", "+49 170 1234567",
    ])
    func isNotSecret(_ text: String) { #expect(!SecretFinder.looksSecret(text)) }

    /// Each has letters of both cases and digits that change places often enough, so only what it is saves it.
    @Test(arguments: [
        "iPhone17ProMax256GB", "SHA256ToMD5Hash2", "Base64ToUTF8String", "makeV2ToV3Clip", "MacBookPro16M4Max",
        "Screenshot_20270101_at_10h30", "user.Id3x4Z5", "x1Y2z::a4B5c6", "x1Y2z->a4B5c6", "x1Y2z3A4b5()",
        "xK9mQ2vL8pR4.pdf", "a1B2c3D4e5@q4.de", "src/xK9mQ2vL8pR4", "550E8400-e29b-41D4-a716-446655440000",
        "d0F6757a9C1b2E3f", "iPhone17とMac4台とiPad2台",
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
