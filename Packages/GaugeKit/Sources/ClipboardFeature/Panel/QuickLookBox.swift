import GaugeUI
import QuickLookUI
import SwiftUI
import UniformTypeIdentifiers

/// What ``QuickLook`` shows, with its name above it, in a window of its own.
struct QuickLookBox: View {
    let look: QuickLook

    @Environment(\.accessibilityReduceTransparency) private var isSolid
    /// Brings VoiceOver to this window, which never has the keyboard.
    @AccessibilityFocusState private var isRead: Bool
    @State private var page = 0

    private var files: [QuickLookFile] { if case .files(let files) = look.content { files } else { [] } }
    /// The file that is shown.
    private var file: QuickLookFile? { files.indices.contains(page) ? files[page] : files.first }

    var body: some View {
        if let clip = look.clip {
            let shape = RoundedRectangle(cornerRadius: PanelBackground.radius, style: .continuous)
            VStack(spacing: 0) {
                header(of: clip).padding(.horizontal, 10).frame(height: QuickLookSize.bar - 1)
                Divider()
                content(of: clip).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .clipShape(shape)
            .background { PanelBackground(isSolid: isSolid, isDense: true) }
            .onChange(of: clip.id) { page = 0 }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Quick Look", bundle: .module))
            .onAppear { isRead = true }
        }
    }

    // MARK: Above

    private func title(of clip: Clip) -> String {
        if look.content == .hidden { return clip.name ?? CardText.hiddenName(of: clip.kind) }
        if let name = clip.name ?? file?.url.lastPathComponent { return name }
        if case .color(let code) = look.content { return code }
        // Of a text, all is seen below.
        return CardText.name(of: clip.kind)
    }

    /// Like the title bar of a window: closing it at the start, and the name in the middle.
    private func header(of clip: Clip) -> some View {
        HStack(spacing: 10) {
            Button {
                look.close()
            } label: {
                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical).imageScale(.large)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(Text("Close Quick Look", bundle: .module))
            .accessibilityLabel(Text("Close Quick Look", bundle: .module))
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Text(verbatim: title(of: clip)).font(.headline).lineLimit(1).truncationMode(.middle)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isRead)
                detail(of: clip).foregroundStyle(.quiet).lineLimit(1).fixedSize()
            }
            .layoutPriority(1)
            // A stack has its room also with nothing in it.
            HStack { if files.count > 1 { pager.fixedSize() } }.frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    @ViewBuilder private func detail(of clip: Clip) -> some View {
        switch look.content {
        case .text(_, isWhole: false): Text("Only the beginning is shown", bundle: .module)
        case .picture:
            if let size = clip.pixelSize {
                Text(verbatim: "\(Int(size.width).formatted()) × \(Int(size.height).formatted())")
            }
        default: EmptyView()
        }
    }

    private var pager: some View {
        HStack(spacing: 4) {
            turn(-1, "chevron.backward", Text("Previous File", bundle: .module))
            Text("\((page + 1).formatted()) of \(files.count.formatted())", bundle: .module).monospacedDigit()
                .foregroundStyle(.quiet)
            turn(1, "chevron.forward", Text("Next File", bundle: .module))
        }
    }

    private func turn(_ step: Int, _ symbol: String, _ name: Text) -> some View {
        Button {
            page += step
        } label: {
            Image(systemName: symbol).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!files.indices.contains(page + step))
        .help(name)
        .accessibilityLabel(name)
    }

    // MARK: Content

    @ViewBuilder private func content(of clip: Clip) -> some View {
        switch look.content {
        case .loading: Color.clear
        case .hidden: HiddenCard(kind: clip.kind)
        case .searching, .silent, .gone, .failed: reason
        case .text(let text, _):
            PlainText(text: text, label: CardText.name(of: clip.kind), isCode: CardText.looksLikeCode(text))
        case .picture(let picture):
            Image(decorative: picture, scale: 2).resizable().scaledToFit()
                // A small one isn't blown up.
                .frame(maxWidth: CGFloat(picture.width), maxHeight: CGFloat(picture.height))
                .padding(QuickLookSize.margin)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: clip.imageText ?? CardText.name(of: .image)))
        case .color(let code): ColorCard(code: code)
        case .files:
            if let file {
                if file.isPreviewed { FilePreview(file: file.url) } else { FileIcon(file: file) }
            }
        }
    }

    /// Why there is nothing to see.
    @ViewBuilder private var reason: some View {
        switch look.content {
        case .searching: note(Text("Looking for its files…", bundle: .module), "magnifyingglass")
        case .silent: note(Text("Its disk doesn't respond", bundle: .module), "externaldrive.badge.xmark")
        case .gone: note(Text("Can't be found", bundle: .module), "questionmark.folder")
        default: note(Text("This can't be shown", bundle: .module), "eye.slash")
        }
    }

    private func note(_ text: Text, _ symbol: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 20)).accessibilityHidden(true)
            text
        }
        .foregroundStyle(.quiet)
    }
}

/// The icon, name and size of a file that isn't previewed.
private struct FileIcon: View {
    let file: QuickLookFile

    var body: some View {
        VStack(spacing: 6) {
            // That of its kind: its own would have to be read from it.
            Image(nsImage: NSWorkspace.shared.icon(for: file.type)).resizable().frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text(verbatim: file.url.lastPathComponent).fontWeight(.semibold).lineLimit(2).truncationMode(.middle)
                .multilineTextAlignment(.center)
            if let size = file.size { Text(Int64(size), format: .byteCount(style: .file)).foregroundStyle(.quiet) }
        }
        .padding(20)
        .accessibilityElement(children: .combine)
    }
}

/// The system's preview of a file, as in Finder, as a part of this window.
private struct FilePreview: NSViewRepresentable {
    let file: URL

    func makeNSView(context: Context) -> NSView {
        guard let view = QLPreviewView(frame: .zero, style: .normal) else { return NSView() }
        // It is closed when it goes, and can't be used after that.
        view.shouldCloseWithWindow = false
        view.autostarts = false
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let view = view as? QLPreviewView, view.previewItem?.previewItemURL != file else { return }
        view.previewItem = file as NSURL
    }

    static func dismantleNSView(_ view: NSView, coordinator: ()) { (view as? QLPreviewView)?.close() }
}
