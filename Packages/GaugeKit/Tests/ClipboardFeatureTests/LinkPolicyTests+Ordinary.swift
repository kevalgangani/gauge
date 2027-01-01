import Foundation
import Testing

@testable import ClipboardFeature

/// The line between ordinary links and those that do something.
extension LinkPolicyTests {
    private static let hex = "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6"
    private static let uuid = "550e8400-e29b-41d4-a716-446655440000"

    /// Whether `rest`, after a host, may be opened.
    private func opens(_ rest: String) async throws -> Bool {
        let url = try #require(URL(string: "https://a.com/" + rest))
        return await LinkPolicy { _ in ["8.8.8.8"] }.allowed(url) == .allowed(url)
    }

    @Test(arguments: [
        "next=login/abc", "url=b.com/reset/abc", "redirect=..%2Flogin%2Fabc", "r=user/confirm/12", "r=site/login",
        "r=a%5Clogin%5Cb", "r=login/", "r=a=b/login/c",
    ])
    func refusesAPathAsAValue(_ query: String) async throws {
        #expect(try await !opens("?" + query))
    }

    /// The words of the first version, which were whole. Now most are put together from two lists.
    @Test(arguments: [
        "accept", "acceptinvitation", "acceptinvite", "accountactivation", "activate", "activateaccount", "activation",
        "approve", "auth", "authenticate", "authentication", "authorisation", "authorise", "authorization", "authorize",
        "callback", "cancel", "changepassword", "confirm", "confirmation", "confirmemail", "confirmsubscription",
        "delete", "emailconfirmation", "emailverification", "forgotpassword", "invitation", "invitations", "invite",
        "invites", "join", "login", "logoff", "logon", "logout", "lostpassword", "magic", "magiclink", "magiclogin",
        "mfa", "newpassword", "oauth", "oauth2", "onetimelogin", "openid", "openidconnect", "optout", "otp", "passwd",
        "password", "passwordreset", "recover", "recovery", "reset", "resetpassword", "revoke", "saml", "saml2",
        "setpassword", "signin", "signoff", "signon", "signout", "sso", "token", "unsubscribe", "userlogin",
        "verification", "verify", "verifyaccount", "verifyemail", "wplogin",
        // In names as well, where the first version only knew these.
        "email", "hash", "hmac", "jwt", "nonce", "pass", "pin", "pwd", "sid", "ticket",
    ])
    func noWordIsLost(_ word: String) async throws {
        let capital = word.prefix(1).uppercased() + word.dropFirst()
        for name in [
            word, "x_\(word)", "\(word)_x", "x-\(word)", "\(word)-x", "x.\(word)", "x[\(word)]", "x\(capital)",
            "\(word)X", "x_\(word.uppercased())_y", "x1\(word)",
        ] {
            let escaped = name.replacing("[", with: "%5B").replacing("]", with: "%5D")
            #expect(try await !opens("?\(escaped)=1"), "\(name)")
        }
    }

    @Test(arguments: [
        "apikeys", "authcodes", "apikeyid", "otpvalue", "x_apikeys", "apiKeyId", "login2", "x_2fa", "accesskeys",
    ])
    func refusesJoinedNames(_ name: String) async throws {
        #expect(try await !opens("?\(name)=1"))
    }

    // MARK: Titles with an identifier

    @Test(arguments: [
        "My-Page-Title-\(hex)", "how-the-west-was-won-\(uuid)", "some-news-from-rome-\(hex).html",
        "die-schönsten-städte-europas-a-\(uuid)", "новости-дня-сегодня-\(hex)", "दिल्ली-की-खबर-\(uuid)",
        "\(hex)-news-from-rome", "The-10-best-films-ever-\(hex)",
    ])
    func opensTitlesWithAnIdentifier(_ segment: String) async throws {
        #expect(try await opens("x/" + segment))
    }

    @Test(arguments: [
        hex, uuid, "My-Page-\(hex)", "story-\(uuid)", "reset-your-password-\(hex)", "how-to-reset-a-router-\(uuid)",
        "please-sign-in-here-\(uuid)", "please-verifyemail-now-then-\(hex)", "one_two_three-\(hex)",
        "ABCD-EFGH-IJKL-\(hex)", "kJhG-fDsA-qWeR-\(hex)", "a1-b2-c3-\(hex)", "one-two-\(hex)?a=three",
    ])
    func refusesIdentifiersWithoutATitle(_ segment: String) async throws {
        #expect(try await !opens("x/" + segment))
    }

    @Test(arguments: ["commit", "commits", "blob", "tree", "raw", "blame", "Commit"])
    func opensHashesOfCode(_ kind: String) async throws {
        for hash in ["a1b2c3d", "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0", String(repeating: "a1b2", count: 16)] {
            #expect(try await opens("me/code/\(kind)/\(hash)"))
            #expect(try await opens("me/code/\(kind)/\(hash)/src/main.c"))
        }
    }

    @Test(arguments: [
        "x/\(hex)", "commit/x/\(hex)", "commit-x/\(hex)", "commit/\(hex)/\(hex)", "commit/\(uuid)", "commit/\(hex)g",
        "commit/\(hex)\(hex)a1", "commit/kJ7hGfD3sAqWeRtYuIoPzXcV9bNmLkJhGfDs", "x?commit=\(hex)", "commit/login",
    ])
    func refusesOtherHashes(_ rest: String) async throws {
        #expect(try await !opens(rest))
    }

    // MARK: Queries

    @Test(arguments: [
        "authuser=0", "list=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf", "q=login", "query=password", "search=magic",
        "s=reset", "text=verify", "title=Magic+Johnson", "Q=login", "q=login%20page", "q=/login",
        "q=this%20and/or%20that",
        "q=login%20and/or%20signup",
    ])
    func opensTheseQueries(_ query: String) async throws {
        #expect(try await opens("?" + query))
    }

    @Test(arguments: [
        "auth_user=0", "authuserid=0", "x=1&authuser=login", "playlist=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf",
        "list=login", "list=a/login/b", "x_list=\(hex)", "q=site/login/abc", "q=https://b.com/login", "q=a%5Clogin",
        "q=https:/login", "q=\(hex)", "q=token=1", "qq=login", "name=login", "subtitle=verify",
    ])
    func refusesTheseQueries(_ query: String) async throws {
        #expect(try await !opens("?" + query))
    }

    // MARK: Ends of words

    @Test(arguments: [
        "login~abc", "login!", "login!abc", "login@abc", "login+abc", "login%7Cabc", "login%20abc", "abc@login",
        "login2",
        "login123456", "verify-123456", "invite-abc123", "verify_123456", "reset-password-123456", "invite-abc123-def",
        "confirm-12-34", "sign-in-2",
    ])
    func refusesWordsWithAnEnd(_ text: String) async throws {
        #expect(try await !opens(text))
        #expect(try await !opens("x/\(text)/y"))
        #expect(try await !opens("?action=\(text)"))
    }

    @Test(arguments: [
        "magic-8-ball", "The%20Magic%20Flute", "The+Magic+Flute", "confirm-2024-election", "news-123456", "news2024",
        "reset-design-123456", "a~b!c@d", "v2", "2024", "joined-123456",
    ])
    func opensThoseThatOnlyLookIt(_ text: String) async throws {
        #expect(try await opens(text))
    }
}
