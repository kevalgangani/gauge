import SwiftUI

/// The names of files. Those that are gone are pale, and the card says so.
struct FilesCard: View {
    private static let shown = 6

    let clip: Clip
    let isMissing: Bool

    var body: some View {
        let names = CardText.fileNames(of: clip)
        // The line that says so needs room.
        let shown = isMissing ? Self.shown - 1 : Self.shown
        VStack(alignment: .leading, spacing: 9) {
            Group {
                ForEach(Array(names.prefix(shown).enumerated()), id: \.offset) { _, name in
                    HStack(spacing: 9) {
                        Image(systemName: "doc").foregroundStyle(.tint).frame(width: 16).accessibilityHidden(true)
                        Text(verbatim: name).lineLimit(1).truncationMode(.middle)
                    }
                }
                if names.count > shown || clip.characterCount > Clip.excerptLimit {
                    Text(verbatim: CardText.moreFiles(than: shown, in: clip)).foregroundStyle(.secondary)
                        .padding(.leading, 25)
                }
            }
            .opacity(isMissing ? 0.45 : 1)
            if isMissing {
                Spacer(minLength: 0)
                Label {
                    Text("Can't be found", bundle: .module)
                } icon: {
                    Image(systemName: "questionmark.folder").accessibilityHidden(true)
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
    }
}
