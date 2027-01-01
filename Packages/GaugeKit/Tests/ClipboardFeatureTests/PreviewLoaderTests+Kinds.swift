import Testing
import UniformTypeIdentifiers

@testable import ClipboardFeature

/// What follows a picture that can't be used.
extension PreviewLoaderTests {
    /// One of a kind that isn't read doesn't end the search, whatever the site calls it.
    @Test(arguments: [UTType.heic, UTType("public.avif") ?? .data])
    func aPictureOfAnotherKindLeavesTheNext(_ type: UTType) async throws {
        try await Harness.run { harness in
            let other = MadeUpPicture.data(64, 64, type: type)
            for path in ["/x.png", "/x.avif"] {
                harness.site[path] = .picture(other)
                harness.site[path]?.headers["Content-Type"] = path == "/x.png" ? "image/png" : "image/avif"
            }
            harness.site["/y.png"] = .picture(MadeUpPicture.data(30, 20))
            func tags(_ paths: String...) -> String {
                paths.map { "<meta property=og:image content=\($0)>" }.joined()
            }
            harness.site["/a"] = .html("<title>A</title>" + tags("/x.png", "/x.avif", "/y.png"))
            let first = try await harness.load("/a").preview
            #expect(try first?.state == .ready && harness.picture(first)?.width == 30)
            #expect(harness.site.asked == ["/a", "/x.png", "/x.avif", "/y.png"])
            let icons = "<link rel=icon href=/x.avif><link rel=icon href=/y.png>"
            harness.site["/b"] = .html("<title>B</title>" + tags("/x.png", "/x.avif") + icons)
            let second = try await harness.load("/b").preview
            #expect(second?.state == .noImage && second?.iconFile != nil)
            #expect(harness.site.asked.suffix(5) == ["/b", "/x.png", "/x.avif", "/x.avif", "/y.png"])
        }
    }
}
