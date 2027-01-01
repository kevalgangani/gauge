import AppKit
import ImageIO
import SQLiteKit

extension ClipForm {
    /// Plain text.
    init(plainText text: String) {
        self.init(type: NSPasteboard.PasteboardType.string.rawValue, data: Data(text.utf8))
    }
}

/// How an item is put into the tables and read from them.
extension ClipStore {
    /// What ``clip(from:)`` reads, of `clips` and of `previews` beside it.
    static let selectClips = """
        SELECT clips.id, kind, excerpt, name, sourceID, sourceName, isOtherDevice, date, isPinned, collection, isSecret,
        hasStyles, clips.byteCount, characterCount, width, height, imageText, state, title, site, imageFile,
        iconFile, tries FROM clips LEFT JOIN previews ON clip = clips.id
        """

    static func clip(from row: SQLiteStatement) -> Clip {
        Clip(
            id: row.int64(at: 0), kind: ClipKind(rawValue: row.text(at: 1)) ?? .text, excerpt: row.text(at: 2),
            name: row.optionalText(at: 3),
            source: ClipSource(
                bundleID: row.optionalText(at: 4), name: row.optionalText(at: 5), isOtherDevice: row.bool(at: 6)),
            date: Date(timeIntervalSinceReferenceDate: row.double(at: 7)), isPinned: row.bool(at: 8),
            collectionID: row.optionalInt64(at: 9), isSecret: row.bool(at: 10), hasStyles: row.bool(at: 11),
            byteCount: Int(row.int64(at: 12)), characterCount: Int(row.int64(at: 13)),
            pixelSize: row.isNull(at: 14) ? nil : CGSize(width: row.double(at: 14), height: row.double(at: 15)),
            imageText: row.optionalText(at: 16), preview: preview(from: row))
    }

    private static func preview(from row: SQLiteStatement) -> LinkPreview? {
        guard let state = row.optionalText(at: 17) else { return nil }
        return LinkPreview(
            state: LinkPreview.State(rawValue: state) ?? .unreachable, title: row.optionalText(at: 18),
            site: row.text(at: 19), imageFile: row.optionalText(at: 20), iconFile: row.optionalText(at: 21),
            tries: Int(row.int64(at: 22)))
    }

    func clip(_ id: Int64, in database: SQLiteDatabase) throws -> Clip? {
        // not a text: SQL
        try database.rows("\(Self.selectClips) WHERE clips.id = ?", id, read: Self.clip(from:)).first
    }

    /// The item `id`, which must be there.
    func existing(_ id: Int64, in database: SQLiteDatabase) throws -> Clip {
        guard let clip = try clip(id, in: database) else { throw ClipStoreError.notFound }
        return clip
    }

    // MARK: Content

    /// Puts `copied` in place of what `id` holds. Where it is from and whether it is hidden stay as they are.
    func setContent(
        _ copied: Copied, of id: Int64, in database: SQLiteDatabase, _ edit: inout Edit
    ) throws {
        let styles = [NSPasteboard.PasteboardType.rtf, .html].map(\.rawValue)
        // One that an app handed over is read letter by letter otherwise, which takes seconds.
        var text = copied.text
        text.makeContiguousUTF8()
        let isInForm = copied.forms.first == ClipForm(plainText: text)
        let size = copied.kind == .image ? copied.forms.first.flatMap { Self.pixelSize(of: $0.data) } : nil
        try database.run(
            """
            UPDATE clips SET digest = ?, kind = ?, excerpt = ?, text = ?, hasStyles = ?, byteCount = ?,
                characterCount = ?, width = ?, height = ? WHERE id = ?
            """, copied.digest, copied.kind.rawValue, Self.excerpt(of: text), isInForm ? nil : text,
            copied.forms.contains { styles.contains($0.type) }, copied.byteCount, text.count,
            size.map { Double($0.width) }, size.map { Double($0.height) }, id)
        try removeForms(of: id, in: database, &edit)
        for (ordinal, form) in copied.forms.enumerated() {
            var file: ClipFiles.File?
            if form.data.count > Self.blobLimit {
                let written = try files.write(form.data, to: .blobs)
                edit.written.append(written)
                file = written
            }
            try database.run(
                "INSERT INTO forms(clip, ordinal, type, data, file) VALUES (?, ?, ?, ?, ?)", id, ordinal, form.type,
                file == nil ? form.data : nil, file?.name)
        }
    }

    private func removeForms(of id: Int64, in database: SQLiteDatabase, _ edit: inout Edit) throws {
        let old = try database.rows("SELECT file FROM forms WHERE clip = ?", id) { $0.optionalText(at: 0) }
        guard !old.isEmpty else { return }
        edit.obsolete += old.compactMap { $0.map { ClipFiles.File(folder: .blobs, name: $0) } }
        edit.erases = true
        try database.run("DELETE FROM forms WHERE clip = ?", id)
    }

    /// The forms of `id`; nil when the file of one is gone.
    func forms(of id: Int64, in database: SQLiteDatabase) throws -> [ClipForm]? {
        let forms = try database.rows("SELECT type, data, file FROM forms WHERE clip = ? ORDER BY ordinal", id) { row in
            guard let name = row.optionalText(at: 2) else {
                return ClipForm(type: row.text(at: 0), data: row.data(at: 1)) as ClipForm?
            }
            return try files.read(ClipFiles.File(folder: .blobs, name: name))
                .map { ClipForm(type: row.text(at: 0), data: $0) }
        }
        return forms.contains(nil) ? nil : forms.compactMap(\.self)
    }

    /// The text of an item whose first form is exactly that.
    static func text(of forms: [ClipForm]) -> String {
        // `String(bytes:encoding:)` leaves out the mark some texts start with. These bytes are from a text.
        // swiftlint:disable:next optional_data_string_conversion
        forms.first.map { String(decoding: $0.data, as: UTF8.self) } ?? ""
    }

    /// The start of `text`. One character can have any number of accents, so there is a limit for those too.
    private static func excerpt(of text: String) -> String {
        let start = text.prefix(Clip.excerptLimit)
        return String(String.UnicodeScalarView(start.unicodeScalars.prefix(20 * Clip.excerptLimit)))
    }

    /// The size a picture is shown in, from its first bytes.
    private static func pixelSize(of data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double,
            let height = properties[kCGImagePropertyPixelHeight] as? Double
        else { return nil }
        // From 5 on, a photo is turned on its side.
        let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    // MARK: Previews and texts of pictures

    /// Saves what the link `id` leads to. The store names the files for `image` and `icon`. Without new data the
    /// file that is there stays if `preview` names it, and is deleted otherwise.
    func setPreview(_ preview: LinkPreview, image: Data?, icon: Data?, _ id: Int64) throws {
        try changing { database, edit in
            // It may have been deleted while the page was loading.
            guard let old = try clip(id, in: database) else { return }
            edit.onlyPreviews = [id]
            try removePreview(of: id, in: database, &edit)
            func file(_ data: Data?, _ given: String?, _ old: String?) throws -> ClipFiles.File? {
                if let data {
                    let file = try files.write(data, to: .previews)
                    edit.written.append(file)
                    return file
                }
                guard let old, given == old else { return nil }
                let file = ClipFiles.File(folder: .previews, name: old)
                edit.obsolete.removeAll { $0 == file }
                return file
            }
            let image = try file(image, preview.imageFile, old.preview?.imageFile)
            let icon = try file(icon, preview.iconFile, old.preview?.iconFile)
            try database.run(
                """
                INSERT INTO previews(clip, state, title, site, imageFile, iconFile, tries, byteCount)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """, id, preview.state.rawValue, preview.title, preview.site, image?.name, icon?.name, preview.tries,
                [image, icon].compactMap(\.self).reduce(0) { $0 + files.size(of: $1) })
            try index(id, in: database, &edit)
        }
    }

    /// Deletes the preview of `id`. The search still has its title, until the item is indexed again.
    func removePreview(of id: Int64, in database: SQLiteDatabase, _ edit: inout Edit) throws {
        let old = try database.rows("SELECT imageFile, iconFile FROM previews WHERE clip = ?", id) {
            [$0.optionalText(at: 0), $0.optionalText(at: 1)]
        }
        guard !old.isEmpty else { return }
        edit.obsolete += old.joined().compactMap { $0.map { ClipFiles.File(folder: .previews, name: $0) } }
        edit.erases = true
        try database.run("DELETE FROM previews WHERE clip = ?", id)
    }

    /// Saves the text found in the picture `id`. An empty one says that there is none, and nil that nobody looked.
    func setImageText(_ text: String?, _ id: Int64) throws {
        try changing { database, edit in
            if try clip(id, in: database)?.imageText != nil { edit.erases = true }
            try database.run("UPDATE clips SET imageText = ? WHERE id = ?", text, id)
            try index(id, in: database, &edit)
        }
    }

    /// The picture `id` alone, without its other forms; nil when it or its file is gone, or that file is closed to
    /// Gauge. Nothing of this passes by itself. What may is thrown.
    func picture(_ id: Int64) throws -> Data? {
        try reading { database in
            try database.rows("SELECT data, file FROM forms WHERE clip = ? AND ordinal = 0", id) { row in
                guard let name = row.optionalText(at: 1) else { return row.data(at: 0) as Data? }
                do {
                    return try files.read(ClipFiles.File(folder: .blobs, name: name))
                } catch CocoaError.fileReadNoPermission {
                    return nil
                }
            }.first ?? nil
        }
    }

    /// How wide and high a picture is at least to be read.
    private static let smallestRead = 32

    /// The pictures whose text nobody looked for yet, the newest first. Hidden ones and very small ones aren't to be
    /// read. One whose size isn't known is listed.
    func imagesWithoutText(limit: Int) throws -> [Int64] {
        try reading { database in
            try database.rows(
                """
                SELECT id FROM clips WHERE kind = ?1 AND imageText IS NULL AND NOT isSecret
                    AND (width IS NULL OR MIN(width, height) >= ?2) ORDER BY position DESC LIMIT ?3
                """, ClipKind.image.rawValue, Self.smallestRead, limit
            ) { $0.int64(at: 0) }
        }
    }
}
