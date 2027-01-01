import Foundation
import Testing

@testable import ClipboardFeature

/// The line between ordinary links and those that do something.
extension LinkPolicyTests {
    private static let hex = "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6"
    private static let uuid = "550e8400-e29b-41d4-a716-446655440000"
    /// 32 bytes, as they are written in addresses.
    private static let base64 = "q3Zt8LwXv1Rk_9sYb2NfHc7-TgPd4MjUe6QaVx0KoBi"

    /// Whether `rest`, after a host, may be opened.
    private func opens(_ rest: String, on host: String = "a.com") async throws -> Bool {
        let url = try #require(URL(string: "https://\(host)/" + rest))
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
        let middle = word.index(word.startIndex, offsetBy: word.count / 2)
        let inside = word[..<middle] + word[middle...].prefix(1).uppercased() + word[middle...].dropFirst()
        for name in [
            word, "x_\(word)", "\(word)_x", "x-\(word)", "\(word)-x", "x.\(word)", "x[\(word)]", "x\(capital)",
            "\(word)X", "x_\(word.uppercased())_y", "x1\(word)",
            // A capital inside the word, as in `signIn`, and a digit beside it.
            "x1\(inside)", "1\(inside)", "\(inside)1x", "\(inside)2Id",
        ] {
            let escaped = name.replacing("[", with: "%5B").replacing("]", with: "%5D")
            #expect(try await !opens("?\(escaped)=1"), "\(name)")
        }
    }

    @Test(arguments: [
        "apikeys", "authcodes", "apikeyid", "otpvalue", "x_apikeys", "apiKeyId", "login2", "x_2fa", "accesskeys",
        "step2SignIn", "user1LogIn", "1signIn", "signIn2Id", "v2SignOut", "x1signIn", "signIn1x", "a1apiKey2",
    ])
    func refusesJoinedNames(_ name: String) async throws {
        #expect(try await !opens("?\(name)=1"))
    }

    // MARK: Random parts

    /// Known losses: ordinary articles that get no preview. Their sites write a random identifier beside the title, as
    /// others do beside "complete your registration", and no list tells all such requests from titles.
    @Test(arguments: [
        "Our-Page-Title-\(hex)", "how-the-west-was-won-\(uuid)", "some-news-from-rome-\(hex).html",
        "die-schönsten-städte-europas-a-\(uuid)", "новости-дня-сегодня-\(hex)", "दिल्ली-की-खबर-\(uuid)",
        "\(hex)-news-from-rome", "Der-Weg-ist-das-Ziel-\(hex)", "東京-の-天気-\(hex)", "create-a-website-with-swift-\(hex)",
        "The-10-best-films-ever-\(hex)", "My-Page-\(hex)", "how-to-reset-a-router-\(uuid)",
        "the-secret-garden-book-\(hex)",
    ])
    func losesTitlesWithAnIdentifier(_ segment: String) async throws {
        #expect(try await !opens("x/" + segment))
    }

    @Test(arguments: [
        "complete-your-registration", "create-your-account-fr", "confirming-your-email-address",
        "subscribe-to-our-newsletter", "how-the-west-was-won", "Create-Your-Account", "reset-your-password",
        "finish-setting-up-your-account", "claim-your-free-gift", "a-b-c", "one_two_three", "ABCD-EFGH-IJKL",
    ])
    func refusesIdentifiersWhateverIsBeside(_ text: String) async throws {
        for random in [Self.hex, Self.uuid, Self.base64] {
            #expect(try await !opens("x/\(text)-\(random)"), "\(random)")
            #expect(try await !opens("\(text)-\(random)/edit"), "\(random)")
        }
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
        "commit/\(hex)\(hex)a1", "commit/kJ7hGfD3sAqWeRtYuIoPzXcV9bNmLkJhGfDs", "x?commit=\(hex)",
        "me/code/commit/login",
        // Without an owner and a project it is no address of code.
        "raw/\(hex)", "blob/\(hex)", "x/raw/\(hex)", "x/commit/\(hex)", "x/tree/\(hex)", "blame/\(hex)",
        "commits/\(hex)",
        "me/code/commit/x/\(hex)", "me/code/commit/\(hex)/\(hex)", "me/code/commit/\(uuid)", "me/code/commit/\(hex)g",
        "me/code/commit/\(hex)\(hex)a1", "me/code/commit-x/\(hex)",
    ])
    func refusesOtherHashes(_ rest: String) async throws {
        #expect(try await !opens(rest))
    }

    // MARK: Queries

    @Test(arguments: [
        "authuser=0", "q=login", "search_query=login", "k=magic", "keyword=reset", "k=password+manager",
        "query=password", "search=magic",
        "s=reset", "text=verify", "title=Magic+Johnson", "Q=login", "q=login%20page", "q=/login",
        "q=this%20and/or%20that",
        "q=login%20and/or%20signup", "q=b.com/x%20login", "q=login%20https://b.com/x%20login",
    ])
    func opensTheseQueries(_ query: String) async throws {
        #expect(try await opens("?" + query))
    }

    @Test(arguments: [
        "auth_user=0", "authuserid=0", "x=1&authuser=login", "playlist=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf",
        "list=login", "list=a/login/b", "x_list=\(hex)", "q=site/login/abc", "q=https://b.com/login", "q=a%5Clogin",
        "q=https:/login", "q=\(hex)", "q=token=1", "qq=login", "name=login", "subtitle=verify",
        "list=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf", "q=https://b.com/login%20how", "q=b.com/login+how+to",
        "q=how%20to%20b.com/reset/1%20now", "k=site/login", "search_query=https://b.com/login%20x",
    ])
    func refusesTheseQueries(_ query: String) async throws {
        #expect(try await !opens("?" + query))
    }

    @Test(arguments: [
        "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be", "WWW.YouTube.com.",
    ])
    func opensPlaylists(_ host: String) async throws {
        let list = "playlist?list=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf"
        let url = try #require(URL(string: "https://\(host)/\(list)"))
        let answer = await LinkPolicy { _ in ["8.8.8.8"] }.allowed(url)
        #expect(answer != .refused)
        #expect(try await !opens("watch?list=login", on: host))
        #expect(try await !opens("watch?v=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf", on: host))
    }

    @Test(arguments: ["a.com", "notyoutube.com", "youtube.com.a.com", "youtube.a.com", "x.youtu.be", "youtube.de"])
    func refusesListsElsewhere(_ host: String) async throws {
        #expect(try await !opens("playlist?list=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf", on: host))
    }

    /// A value of several words is mostly something to read.
    @Test(arguments: [
        "magic+mouse", "Reset+Buttons", "login+abc", "login%20abc", "Magic%20Mouse%202", "login:%20how%20it%20works",
        "oauth2+guide", "the+login+123",
        // The first word that isn't often with the listed ones has no digit.
        "magic+mouse+2", "verify+email+templates+2027", "login+with+oauth2+guide", "Login:+chapter+2",
        "login.php+explained", "/magic.html%20mouse%202",
    ])
    func opensValuesOfSeveralWords(_ value: String) async throws {
        #expect(try await opens("?name=\(value)"))
    }

    @Test(arguments: [
        "login+a1b2c3", "login%20123456", "verify+my+email", "reset+password", "sign-in+a1", "verify-123456+x",
        "x/login+a1b2c3", "b.com/reset+password",
        // More words of the same kind before the code.
        "verify+email+a1b2c3", "reset+your+password+a1b2c3", "verify+your+e-mail:+a1b2c3", "confirm+password-reset+a1",
        "login+oauth2+guide", "login+with+oauth2+a1b2c3", "verify+my+email2+x",
        // Blanks around an address, and after it.
        "/login.php%20", "https://b.com/verify.html%20", "%20/login.php", "+/user.login+", "/login.php%20/x",
        "%0Alogin:abc%0A", "/reset.aspx%20x1", "login.php+a1b2c3", "login:abc+a1", "reset,now+a1", "user.login+a1",
        "/login.php%3Bx+a1", "reset.html+your+password+a1b2c3", "sign.in+a1",
        "sign.in%20",
    ])
    func refusesValuesOfSeveralWords(_ value: String) async throws {
        #expect(try await !opens("?name=\(value)"))
    }

    @Test(arguments: [
        "secret", "secret/abc", "shared_invite/zt-abc", "joinchat/AbCd", "sharedInvite", "auth0/login", "auth1",
    ])
    func refusesMoreWords(_ path: String) async throws {
        #expect(try await !opens(path))
        #expect(try await !opens("x/" + path))
    }

    @Test(arguments: ["auth0", "auth0/docs", "blog/Auth0", "secret-garden", "secretary"])
    func opensNamesWithWords(_ path: String) async throws {
        #expect(try await opens(path))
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
        // In a value several words are something to read.
        #expect(try await opens("?action=\(text)") == ["login+abc", "login%20abc"].contains(text))
    }

    @Test(arguments: [
        "magic-8-ball", "The%20Magic%20Flute", "The+Magic+Flute", "confirm-2024-election", "news-123456", "news2024",
        "reset-design-123456", "a~b!c@d", "v2", "2024", "joined-123456",
    ])
    func opensThoseThatOnlyLookIt(_ text: String) async throws {
        #expect(try await opens(text))
    }
}
