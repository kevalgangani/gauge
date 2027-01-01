import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins what each card shows, and what VoiceOver says of it.
@MainActor
@Suite(.serialized) struct CardTests {
    private func host(_ view: some View) -> HostedView { HostedView(view, width: 226) }

    private func card(_ clip: Clip, _ state: CardState = CardState(), matching: String = "") -> CardView {
        CardView(clip: clip, state: state, matching: matching, now: SampleClips.now)
    }

    /// All that VoiceOver can find in `view`.
    private func words(_ view: some View) async throws -> [String] {
        let hosted = host(view)
        return try await hosted.elements().flatMap { [$0.label, $0.text, $0.help] + $0.actionNames }
            .filter { !$0.isEmpty }
    }

    // MARK: In words

    @Test func aCardSaysWhatItIs() async throws {
        let link = SampleClips.link(SampleClips.coast, .ready, title: "Destinations on the rise")
        #expect(try await words(card(link)) == ["Link, Destinations on the rise, from Safari, 2 minutes ago"])
    }

    @Test func eachKindHasItsName() {
        func spoken(_ clip: Clip, _ state: CardState = CardState(), matching: String = "") -> String {
            CardText.spoken(
                clip, state, app: clip.source.name, matching: matching, now: SampleClips.now)
        }
        #expect(spoken(SampleClips.clip(.text, "a\n b")) == "Text, a b, from Safari, 2 minutes ago")
        #expect(spoken(SampleClips.clip(.color, "#1F8FA6")) == "Color, #1F8FA6, from Safari, 2 minutes ago")
        #expect(
            spoken(SampleClips.clip(.files, "a.pdf\nb.pdf"), CardState(isMissing: true))
                == "Files, a.pdf, b.pdf, can't be found, from Safari, 2 minutes ago")
        var image = SampleClips.clip(.image, minutes: 0)
        #expect(spoken(image) == "Image, from Safari, now")
        image.imageText = "Monthly\nrainfall"
        #expect(spoken(image, matching: "rain") == "Image, text in image: Monthly rainfall, from Safari, now")
        image.name = "Chart"
        image.isPinned = true
        image.source = ClipSource(isOtherDevice: true)
        #expect(spoken(image) == "Image, Chart, pinned, from another device, now")
        #expect(
            CardText.spoken(image, CardState(collection: "Travel"), app: nil, matching: "", now: SampleClips.now)
                == "Image, Chart, pinned, in Travel, from another device, now")
    }

    @Test func aLongTextIsReadOnlyAtItsStart() {
        let clip = SampleClips.clip(.text, SampleClips.longText)
        #expect(CardText.title(of: clip, isHidden: false).count <= CardText.titleLimit + 1)
    }

    // MARK: Hidden

    @Test func hiddenTextIsNowhereInTheCard() async throws {
        func secret(_ text: String) -> Clip {
            var clip = SampleClips.clip(.text, text)
            clip.isSecret = true
            return clip
        }
        let (short, long) = (secret("hunter2Xy"), secret("another-Secret-that-is-Much-longer 47"))
        let hidden = CardState(isHidden: true)
        #expect(try await words(card(short, hidden)) == ["Hidden text, from Safari, 2 minutes ago"])
        for isDark in [false, true] {
            let pictures = [short, long].map { ViewRenderer.image(of: card($0, hidden), width: 226, isDark: isDark) }
            #expect(pictures[0] != nil && pictures[0]?.tiffRepresentation == pictures[1]?.tiffRepresentation)
        }
        #expect(try await words(card(short)) == ["Text, hunter2Xy, from Safari, 2 minutes ago"])
        let shown = ViewRenderer.image(of: card(short), width: 226, isDark: false)
        let dots = ViewRenderer.image(of: card(short, hidden), width: 226, isDark: false)
        #expect(shown?.tiffRepresentation != dots?.tiffRepresentation)
    }

    // MARK: Links

    @Test(arguments: LinkPreview.State.allCases) func aLinkCardInEachState(_ state: LinkPreview.State) async throws {
        let title = [.ready, .noImage].contains(state) ? "Destinations on the rise" : nil
        let found = try await words(LinkCard(clip: SampleClips.link(SampleClips.coast, state, title: title)))
        switch state {
        case .waiting: #expect(found == ["example.com"])
        case .ready: #expect(found == ["Destinations on the rise", "example.com"])
        // Its icon takes the picture's place.
        case .noImage: #expect(found == ["E", "Destinations on the rise", "example.com"])
        case .unreachable: #expect(found == ["example.com", SampleClips.coast])
        case .skipped:
            #expect(found == ["example.com", "https://www.example.com/places/" + CardText.dots(8)])
        }
    }

    @Test func withoutPreviewsALinkShowsItsAddress() async throws {
        #expect(
            try await words(LinkCard(clip: SampleClips.link(SampleClips.coast, nil))) == [
                "example.com", SampleClips.coast,
            ])
    }

    /// What can be a key is covered, wherever in the address it is.
    @Test(arguments: [
        ("https://accounts.example.com/reset?token=abc&b=2#part", "https://accounts.example.com/reset?token=*&b=*#*"),
        ("https://me:pass@example.com:8080/login", "https://*@example.com:8080/login"),
        ("https://me@example.com", "https://*@example.com"),
        ("https://example.com/reset/Zk3vQ9xT2b/", "https://example.com/reset/*/"),
        ("https://example.com/reset/qzxkvbtm", "https://example.com/reset/*"),
        ("https://example.com/482913/confirm", "https://example.com/*/confirm"),
        ("https://example.com/correct-horse-battery-staple", "https://example.com/*"),
        ("https://example.com/Reset-Password", "https://example.com/Reset-Password"),
        ("https://example.com/%61bc", "https://example.com/*"),
        ("https://example.com/login;jsessionid=8F2A/more?x=1", "https://example.com/login;*?x=*"),
        ("https://example.com/verify?c2VjcmV0dG9rZW4=", "https://example.com/verify?*"),
        ("https://example.com/verify?c2VjcmV0dG9rZW4=a", "https://example.com/verify?*"),
        ("https://example.com/verify?flag&token=", "https://example.com/verify?*&*"),
        ("https://4f7a91c2be.login.example.com/", "https://*.login.example.com/"),
        ("https://a1b2-c3d4.example.com/", "https://*.example.com/"),
        ("https://www.mail2.example.com/", "https://www.mail2.example.com/"),
        ("http://192.168.1.20/login", "http://192.168.1.20/login"),
        ("http://router/login", "http://router/login"),
    ]) func whatALinkThatIsNeverOpenedCarriesIsCovered(_ address: String, _ shown: String) {
        let clip = SampleClips.link(address, .skipped)
        #expect(CardText.address(of: clip) == shown.replacingOccurrences(of: "*", with: CardText.dots(8)))
    }

    /// Also where the site's name alone is shown or spoken.
    @Test func aKeyInTheNameOfASiteIsCovered() async throws {
        let clip = SampleClips.link("https://4f7a91c2be.example.com/login", .skipped)
        #expect(try await !words(card(clip)).joined().contains("4f7a"))
        #expect(try await !words(LinkCard(clip: clip)).joined().contains("4f7a"))
    }

    @Test func onlyThePasswordIsCoveredInOtherAddresses() {
        for state in [nil, .waiting, .unreachable, .ready] as [LinkPreview.State?] {
            func address(_ text: String) -> String { CardText.address(of: SampleClips.link(text, state)) }
            #expect(address("https://example.com/a1b2c3;d?b=c#e") == "https://example.com/a1b2c3;d?b=c#e")
            #expect(address("https://me:pa:ss@example.com/a@b") == "https://me:\(CardText.dots(8))@example.com/a@b")
            #expect(address("https://me@example.com/a:b@c") == "https://me@example.com/a:b@c")
        }
    }

    /// The user asked to see it.
    @Test(arguments: [LinkPreview.State.skipped, .unreachable]) func aRevealedLinkShowsItsAddress(
        _ state: LinkPreview.State
    ) async throws {
        let address = "https://me:pass@4f7a91c2be.example.com/reset/Zk3vQ9xT2b?c2VjcmV0dG9rZW4="
        var clip = SampleClips.link(address, state)
        clip.isSecret = true
        #expect(CardText.address(of: clip) == address)
        #expect(CardText.site(of: clip) == "4f7a91c2be.example.com")
    }

    @Test func theNameOfASiteIsTheHost() {
        #expect(CardText.site(of: "https://www.Example.com:8080/a") == "example.com")
        #expect(CardText.site(of: "not an address") == "not an address")
    }

    // MARK: Others

    @Test func emptyLinesAtTheStartOfATextAreLeftOut() async throws {
        #expect(try await words(TextCard(text: "\n  \n\t\r\n  indented\n\nmore")) == ["  indented\n\nmore"])
    }

    @Test func aFoundWordInAPictureIsShown() async throws {
        var clip = SampleClips.clip(.image)
        clip.imageText = "Rain by month\nMonthly rainfall in the north"
        #expect(try await words(ImageCard(clip: clip, matching: "RAINFALL")).contains { $0.contains("rainfall") })
        #expect(FoundText(in: "Monthly rainfall", matching: " ") == nil)
    }

    @Test func theWordsAroundAFoundOneAreShown() throws {
        let text = String(repeating: "one two three ", count: 20) + "needle four five " + "six seven"
        let found = try #require(FoundText(in: text, matching: "NEEDLE zebra"))
        #expect(found.parts.filter(\.isFound).map(\.text) == ["needle"])
        let all = found.parts.map(\.text).joined()
        #expect(all.hasPrefix("…") && all.count < 120 && all.hasSuffix("six seven"))
        #expect(FoundText(in: text, matching: "zebra") == nil)
        #expect(FoundText(in: "aa", matching: "a")?.parts.map(\.text) == ["a", "a"])
    }

    @Test func aFilesCardNamesSomeAndCountsTheRest() async throws {
        let names = (1...9).map { "File \($0).pdf" }
        let clip = SampleClips.clip(.files, names.joined(separator: "\n"))
        #expect(try await words(FilesCard(clip: clip, isMissing: false)) == Array(names[..<6]) + ["and 3 more"])
        let gone = try await words(FilesCard(clip: SampleClips.clip(.files, "a.pdf"), isMissing: true))
        #expect(gone == ["a.pdf", "Can't be found"])
    }

    @Test func codeLooksLikeCode() {
        #expect(CardText.looksLikeCode(SampleClips.code))
        #expect(CardText.looksLikeCode("if (a) {\n\treturn b;\n}"))
        #expect(!CardText.looksLikeCode(SampleClips.note))
        #expect(!CardText.looksLikeCode("14 Harbour Street\nExampleton"))
        #expect(!CardText.looksLikeCode("Dear all,\n\n  the meeting is on Friday.\n\nThanks, and see you there"))
        #expect(!CardText.looksLikeCode("one line;"))
    }

    @Test func aColorsNameCanBeReadOnIt() throws {
        #expect(try #require(Swatch("#1F8FA6")).isDark(over: 1))
        #expect(try !#require(Swatch("#FFE08A")).isDark(over: 1))
        // Nearly clear, so it is what is behind it that counts.
        #expect(try !#require(Swatch("#00000010")).isDark(over: 1))
        #expect(try #require(Swatch("#FFFFFF10")).isDark(over: 0))
        #expect(Swatch("#12") == nil && Swatch("red") == nil)
    }

    @Test func aPictureIsNeitherBlownUpNorCutToAStrip() {
        let area = CGSize(width: 226, height: 202)
        #expect(ImageFit(CGSize(width: 1280, height: 800), in: area, scale: 2).isCut)
        #expect(!ImageFit(CGSize(width: 3000, height: 100), in: area, scale: 2).isCut)
        #expect(ImageFit(CGSize(width: 3000, height: 100), in: area, scale: 2).size.width == 226)
        #expect(ImageFit(CGSize(width: 32, height: 32), in: area, scale: 2).size == CGSize(width: 16, height: 16))
        #expect(ImageFit(nil, in: area, scale: 2).size == area)
    }

    @Test func timesAreThoseOfTheSystem() {
        func time(_ seconds: Double, _ language: String = "en_US") -> String {
            CardText.time(
                SampleClips.now.addingTimeInterval(-seconds), now: SampleClips.now,
                locale: Locale(identifier: language))
        }
        #expect(time(15) == "Now" && time(-30) == "Now" && time(59) == "Now")
        #expect(time(120) == "2 min. ago" && time(3_700) == "1 hr. ago" && time(86_400 * 1.1) == "Yesterday")
        #expect(time(120, "de") == "Vor 2 Min.")
    }

    @Test func anAppWithoutANameHasTheOneItsFileHas() async throws {
        let icons = AppIcons { id in id == "com.example.a" ? AppIcons.App(name: "Example", icon: nil) : nil }
        let source = ClipSource(bundleID: "com.example.a")
        #expect(icons.name(of: source) == nil)
        await icons.load("com.example.a")
        #expect(icons.name(of: source) == "Example")
        #expect(icons.name(of: SampleClips.notes) == "Notes")
        #expect(icons.name(of: ClipSource(name: "x", isOtherDevice: true)) == "Another device")
    }

    @Test func iconsAreFoundOnceAndOnlySomeAreKept() async throws {
        let asked = Asked()
        let icons = AppIcons(limit: 2) { id in
            await asked.add(id)
            return AppIcons.App(name: id, icon: nil)
        }
        for id in ["a", "a", "b", "a", "c"] { await icons.load(id) }
        #expect(await asked.ids == ["a", "b", "c"])
        #expect(Set(icons.apps.keys) == ["a", "c"])
    }

    private actor Asked {
        private(set) var ids: [String] = []
        func add(_ id: String) { ids.append(id) }
    }
}
