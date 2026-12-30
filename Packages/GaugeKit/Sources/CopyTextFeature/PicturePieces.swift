import CoreGraphics

/// Cuts a picture into pieces that macOS's text recognition reads well, and enlarges them.
///
/// It misses letters that are small next to the whole picture: of a large display with text of the usual size
/// it reads next to nothing. And it mistakes letters of few pixels, as on a display that isn't Retina, more
/// than the same ones enlarged.
enum PicturePieces {
    /// The largest piece in which text of 12 points on a display that isn't Retina is read.
    private static let largest = CGSize(width: 1600, height: 900)
    /// How far from the middle a long line may be cut, to find a gap between two words.
    private static let reach: CGFloat = 150
    /// How many times a piece is enlarged. More doesn't help.
    private static let enlargement = 2
    /// How wide a blank strip between two columns is at least; the space between two words is narrower.
    private static let gutter = 24

    /// The pieces, in pixels from the top left corner and in reading order. They touch, and don't overlap.
    static func pieces(of image: CGImage) -> [CGRect] {
        let whole = Area(columns: 0..<image.width, rows: 0..<image.height)
        guard !isSmall(whole), let pixels = Pixels(image) else { return [whole.rect] }
        return split(whole, pixels).map(\.rect)
    }

    /// A picture to read, and where it is in the whole one.
    struct Part {
        let image: CGImage
        let rect: CGRect
    }

    /// `piece` of `image` from left to right, in more than one part if its lines are too long to be read. Each line
    /// is then cut between two words, so the cut isn't straight, and what a part has beyond it is blank.
    static func parts(of image: CGImage, _ piece: CGRect) -> [Part] {
        guard let picture = image.cropping(to: piece) else { return [] }
        let count = Int((piece.width / (largest.width - 2 * reach)).rounded(.up))
        guard piece.width > largest.width, let pixels = Pixels(picture) else {
            return [Part(image: picture, rect: piece)]
        }
        let strips = pixels.lines()
        let cuts = (1..<count).map { number in
            let middle = picture.width * number / count
            return strips.map { rows in pixels.gap(near: middle, reach: Int(reach), rows: rows) }
        }
        return (0..<count).compactMap { number in
            let lefts = number == 0 ? strips.map { _ in 0 } : cuts[number - 1]
            let rights = number == count - 1 ? strips.map { _ in picture.width } : cuts[number]
            guard let start = lefts.min(), let end = rights.max(),
                let context = context(width: end - start, height: picture.height)
            else { return nil }
            context.interpolationQuality = .none
            for (index, rows) in strips.enumerated() {
                let place = CGRect(
                    x: 0, y: picture.height - rows.upperBound, width: context.width, height: rows.count)
                // What is between two words, over the whole strip.
                let blank = CGRect(
                    x: number == 0 ? rights[index] : lefts[index], y: rows.lowerBound, width: 1, height: rows.count)
                if let blank = picture.cropping(to: blank) { context.draw(blank, in: place) }
                let words = CGRect(
                    x: lefts[index], y: rows.lowerBound, width: rights[index] - lefts[index], height: rows.count)
                guard let words = picture.cropping(to: words) else { continue }
                context.draw(
                    words,
                    in: CGRect(
                        x: lefts[index] - start, y: Int(place.minY), width: words.width, height: rows.count))
            }
            let rect = CGRect(
                x: piece.minX + CGFloat(start), y: piece.minY, width: CGFloat(end - start), height: piece.height)
            return context.makeImage().map { Part(image: $0, rect: rect) }
        }
    }

    /// `image`, enlarged.
    static func enlarged(_ image: CGImage) -> CGImage? {
        guard let context = context(width: image.width * enlargement, height: image.height * enlargement) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
        return context.makeImage()
    }

    private static func context(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// `frame`, which is parts of the size of `piece` from its bottom left corner, as parts of the whole
    /// picture's `size`.
    static func frame(_ frame: CGRect, in piece: CGRect, of size: CGSize) -> CGRect {
        CGRect(
            x: (piece.minX + frame.minX * piece.width) / size.width,
            y: (size.height - piece.maxY + frame.minY * piece.height) / size.height,
            width: frame.width * piece.width / size.width, height: frame.height * piece.height / size.height)
    }

    private struct Area {
        var columns: Range<Int>
        var rows: Range<Int>

        var rect: CGRect { CGRect(x: columns.lowerBound, y: rows.lowerBound, width: columns.count, height: rows.count) }
    }

    private static func isSmall(_ area: Area) -> Bool {
        area.columns.count <= Int(largest.width) && area.rows.count <= Int(largest.height)
    }

    private static func split(_ area: Area, _ pixels: Pixels) -> [Area] {
        guard !isSmall(area) else { return [area] }
        // Columns first, so each is read to its end.
        let isWide = area.columns.count > Int(largest.width)
        if isWide, let column = pixels.gutter(in: area.columns, rows: area.rows, width: gutter) {
            let (left, right) = (area.columns.lowerBound..<column, column..<area.columns.upperBound)
            return split(Area(columns: left, rows: area.rows), pixels)
                + split(Area(columns: right, rows: area.rows), pixels)
        }
        // Lower rows of a wide area may have columns although the whole of it has none.
        let height = Int(largest.height)
        guard area.rows.count > height else { return [area] }
        let top = area.rows.lowerBound
        let row = pixels.quietestRow(in: top + height / 2..<top + height, columns: area.columns)
        return split(Area(columns: area.columns, rows: top..<row), pixels)
            + split(Area(columns: area.columns, rows: row..<area.rows.upperBound), pixels)
    }
}

/// How bright each pixel of a picture is.
private struct Pixels {
    private let values: [UInt8]
    private let width: Int
    private let height: Int
    /// From which difference on two pixels next to each other aren't the same background.
    private static let threshold = 12

    init?(_ image: CGImage) {
        width = image.width
        height = image.height
        var values = [UInt8](repeating: 0, count: image.width * image.height)
        let isDrawn = values.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard isDrawn else { return nil }
        self.values = values
    }

    private func differs(_ first: Int, _ second: Int) -> Bool {
        abs(Int(values[first]) - Int(values[second])) > Self.threshold
    }

    /// The middle of the widest blank strip from top to bottom, away from the edges; nil without one of at least
    /// `width`. Blank is where nothing changes from left to right, so a border may go across.
    func gutter(in columns: Range<Int>, rows: Range<Int>, width minimum: Int) -> Int? {
        var isBlank = [Bool](repeating: true, count: columns.count)
        for row in rows {
            let start = row * width
            for column in columns.dropLast() where differs(start + column, start + column + 1) {
                isBlank[column - columns.lowerBound] = false
            }
        }
        let margin = columns.count / 8
        let strip = Self.longestRun(in: isBlank, within: margin..<columns.count - margin)
        guard let strip, strip.count >= minimum else { return nil }
        return columns.lowerBound + (strip.lowerBound + strip.upperBound) / 2
    }

    /// The middle of the highest strip in `rows` where the least changes, along a row and to the next one: between
    /// two lines of text, if there are any.
    func quietestRow(in rows: Range<Int>, columns: Range<Int>) -> Int {
        let changes = rows.map { changes(inRow: $0, columns: columns) }
        let least = changes.min() ?? 0
        let strip = Self.longestRun(in: changes.map { $0 == least }, within: changes.indices)
        return rows.lowerBound + (strip.map { ($0.lowerBound + $0.upperBound) / 2 } ?? rows.count / 2)
    }

    /// How much changes along a row and from the one above it.
    private func changes(inRow row: Int, columns: Range<Int>) -> Int {
        let start = row * width
        return columns.dropLast().count { column in
            row > 0 && differs(start - width + column, start + column) || differs(start + column, start + column + 1)
        }
    }

    /// The rows in strips with a line of text each, if there are blank rows between the lines. Each blank row goes
    /// with the line above it.
    func lines() -> [Range<Int>] {
        let changes = (0..<height).map { changes(inRow: $0, columns: 0..<width) }
        let least = changes.min() ?? 0
        let starts = changes.indices.filter { $0 > 0 && changes[$0] > least && changes[$0 - 1] == least }
        let edges = [0] + starts + [height]
        return zip(edges, edges.dropFirst()).filter { $0 < $1 }.map { $0..<$1 }
    }

    /// The middle of the widest blank gap in `rows` at most `reach` from `column`: between two words, if there are
    /// any.
    func gap(near column: Int, reach: Int, rows: Range<Int>) -> Int {
        let columns = max(column - reach, 0)..<min(column + reach, width - 1)
        let isBlank = columns.map { column in
            rows.allSatisfy { !differs($0 * width + column, $0 * width + column + 1) }
        }
        let gap = Self.longestRun(in: isBlank, within: isBlank.indices)
        return gap.map { columns.lowerBound + ($0.lowerBound + $0.upperBound) / 2 } ?? column
    }

    private static func longestRun(in flags: [Bool], within range: Range<Int>) -> Range<Int>? {
        var longest: Range<Int>?
        var start: Int?
        for index in range.lowerBound...range.upperBound {
            if index < range.upperBound, flags[index] {
                start = start ?? index
            } else if let first = start {
                if index - first > longest?.count ?? 0 { longest = first..<index }
                start = nil
            }
        }
        return longest
    }
}
