import SwiftUI

/// One item in the queue's box: its number, a small picture, one line of text, a menu and, under the pointer, a button
/// that removes it.
struct QueueRow: View {
    static let height: CGFloat = 34

    let queue: PasteQueue
    let entry: PasteQueue.Entry
    /// Its place, from 0.
    let place: Int
    @State private var isHovered = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var hasSwitchControl

    private var isNext: Bool { queue.next?.id == entry.id }
    /// Whether its files are gone.
    private var isMissing: Bool { queue.missing.contains(entry.id) && !isSearched }
    /// Whether the disk with its files doesn't answer.
    private var isSilent: Bool { queue.silent.contains(entry.id) && !isSearched }
    /// Whether they are being looked for, and that takes a while.
    private var isSearched: Bool { queue.searched.contains(entry.id) }

    var body: some View {
        HStack(spacing: 9) {
            content
            SmallButton(
                symbolName: "xmark", size: 9, name: Self.removeName,
                isDrawn: isHovered || hasVoiceOver || hasSwitchControl
            ) { queue.remove(entry.id) }
        }
        .padding(.leading, 7)
        .padding(.trailing, 3)
        .frame(maxHeight: .infinity)
        .background {
            if isNext { ground }
        }
        // Also where nothing is drawn.
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .contextMenu {
            moveUp.disabled(isFirst)
            moveDown.disabled(isLast)
            Divider()
            remove
        }
    }

    // MARK: What can be done with it

    private var isFirst: Bool { place == 0 }
    private var isLast: Bool { place >= queue.entries.count - 1 }

    private var moveUp: some View {
        Button {
            queue.move(from: [place], to: place - 1)
        } label: {
            Text("Move Up", bundle: .module)
        }
    }

    private var moveDown: some View {
        Button {
            queue.move(from: [place], to: place + 2)
        } label: {
            Text("Move Down", bundle: .module)
        }
    }

    private var remove: some View {
        Button {
            queue.remove(entry.id)
        } label: {
            Self.removeName
        }
    }

    /// Lifts the next one off the others.
    private var ground: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        // In dark, the background of text is darker than the box.
        return shape.fill(Color(nsColor: scheme == .dark ? .tertiarySystemFill : .textBackgroundColor))
            .overlay { shape.strokeBorder(.separator) }
    }

    private static var removeName: Text { Text("Remove from Queue", bundle: .module) }

    private var content: some View {
        let title = Self.title(of: entry.clip)
        return HStack(spacing: 9) {
            Text(place + 1, format: .number)
                .monospacedDigit()
                .fontWeight(isNext ? .bold : .regular)
                .foregroundStyle(isNext ? Color(nsColor: .labelColor) : .quietOnGlass)
                .frame(minWidth: 16, alignment: .trailing)
            if isMissing || isSilent {
                Image(systemName: isMissing ? "questionmark.folder" : "externaldrive.badge.xmark").foregroundStyle(
                    .quietOnGlass
                ).frame(width: QueueIcon.side)
            } else {
                QueueIcon(clip: entry.clip)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: entry.clip.isSecret && entry.clip.name == nil ? "••••••••" : title)
                    .foregroundStyle(isMissing || isSilent ? .quietOnGlass : Color(nsColor: .labelColor))
                Group {
                    if isMissing {
                        Text("Can't be found", bundle: .module)
                    } else if isSilent {
                        Text("Its disk doesn't respond", bundle: .module)
                    } else if isSearched {
                        Text("Looking for its files…", bundle: .module)
                    }
                }
                .font(.caption)
                .foregroundStyle(.quietOnGlass)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken(title)))
        .accessibilityActions {
            if !isFirst { moveUp }
            if !isLast { moveDown }
            remove
        }
    }

    private func spoken(_ title: String) -> String {
        let phrases = [(place + 1).formatted(), title]
        let end: String? =
            if isMissing {
                String(localized: "can't be found", bundle: .module)
            } else if isSilent {
                String(localized: "its disk doesn't respond", bundle: .module)
            } else if isSearched {
                String(localized: "looking for its files", bundle: .module)
            } else {
                nil
            }
        return (phrases + [end].compactMap { $0 }).joined(separator: ", ")
    }

    /// What a row calls `clip`, in one line. Of a hidden one it says only that, or the name the user gave it.
    static func title(of clip: Clip) -> String {
        if let name = clip.name { return name }
        if clip.isSecret { return String(localized: "Hidden item", bundle: .module) }
        let lines = clip.excerpt.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        switch clip.kind {
        case .image: return String(localized: "Image", bundle: .module)
        case .files: return lines.joined(separator: ", ")
        case .link: return clip.preview?.title ?? clip.excerpt.replacing(/^https?:\/\//.ignoresCase(), with: "")
        case .text, .color: return lines.first ?? String(localized: "Text", bundle: .module)
        }
    }
}

/// What kind of item it is: the picture itself, the color, or a symbol. The parts of the history's cards can take its
/// place.
struct QueueIcon: View {
    nonisolated static let side: CGFloat = 18

    let clip: Clip

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        Group {
            if clip.isSecret {
                symbol("eye.slash")
            } else if clip.kind == .image {
                picture.frame(width: Self.side, height: Self.side).clipShape(shape)
            } else if clip.kind == .color, let color = Self.color(clip.excerpt) {
                shape.fill(color).overlay { shape.strokeBorder(.separator) }
            } else {
                symbol(Self.symbolName(of: clip.kind))
            }
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityHidden(true)
    }

    /// What was copied, made small in the same way as for a card. It fills its place, or keeps its shape when its size
    /// isn't known.
    private var picture: some View {
        let shape = clip.pixelSize.map { max($0.width, 1) / max($0.height, 1) }
        // A very long one isn't loaded as large as it takes to fill it.
        let side = Self.side * min(shape.map { max($0, 1 / $0) } ?? 1, 4)
        return CardPicture(source: .clip(clip.id, side: side), fills: shape != nil, date: clip.date) { _ in
            symbol(Self.symbolName(of: .image))
        }
        .aspectRatio(shape ?? 1, contentMode: shape == nil ? .fit : .fill)
    }

    private func symbol(_ name: String) -> some View { Image(systemName: name).foregroundStyle(.quietOnGlass) }

    private static func symbolName(of kind: ClipKind) -> String {
        switch kind {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .files: "doc"
        case .color: "paintpalette"
        }
    }

    /// The color of `#RRGGBB` or `#RRGGBBAA`.
    private static func color(_ code: String) -> Color? {
        guard let value = UInt32(code.dropFirst(), radix: 16) else { return nil }
        let all = code.count == 7 ? value << 8 | 0xFF : value
        func part(_ shift: UInt32) -> Double { Double(all >> shift & 0xFF) / 255 }
        return Color(.sRGB, red: part(24), green: part(16), blue: part(8), opacity: part(0))
    }
}
