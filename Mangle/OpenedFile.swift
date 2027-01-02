import Foundation

/// How a file's text was stored, so saving writes it back the same way.
nonisolated struct FileEncoding: Equatable {
    var encoding: String.Encoding
    var hasBOM = false

    static let utf8 = FileEncoding(encoding: .utf8)
}

/// A file the edit document was opened from, and what it looked like on disk then.
nonisolated struct TextFile: Equatable {
    let url: URL
    var encoding: FileEncoding
    /// When the file last changed on disk as far as Mangle knows, to catch edits made elsewhere.
    var modified: Date?
    /// The History entry this document's saves go into, which later saves update. Kept here
    /// rather than in `sourceEntryID`, which means "editing a History entry" to the rest of the app.
    var historyEntryID: UUID?

    var name: String { url.lastPathComponent }
}

/// Reading and writing files handed over by Finder's Open With (or dropped on the app icon).
nonisolated enum OpenedFile {
    enum ReadError: Error {
        case tooLarge
        case notText
    }

    /// Past this the editor would take seconds to lay the text out.
    static let maxBytes = 50_000_000

    static func read(_ url: URL) throws -> (text: String, file: TextFile) {
        let size = try url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maxBytes else { throw ReadError.tooLarge }
        let modified = modificationDate(of: url)
        guard let (text, encoding) = decode(try Data(contentsOf: url)) else { throw ReadError.notText }
        return (text, TextFile(url: url, encoding: encoding, modified: modified))
    }

    /// Read straight from disk: `URL.resourceValues` caches, and would miss an edit made elsewhere.
    /// A symlink's own date doesn't change when its target does, so this dates the target.
    static func modificationDate(of url: URL) -> Date? {
        let path = url.resolvingSymlinksInPath().path
        return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    private static let boms: [(bytes: [UInt8], encoding: String.Encoding)] = [
        ([0xEF, 0xBB, 0xBF], .utf8),
        ([0xFF, 0xFE, 0x00, 0x00], .utf32LittleEndian),
        ([0x00, 0x00, 0xFE, 0xFF], .utf32BigEndian),
        ([0xFF, 0xFE], .utf16LittleEndian),
        ([0xFE, 0xFF], .utf16BigEndian),
    ]

    /// UTF-8 unless a byte order mark says otherwise, then Windows-1252 for old files that
    /// aren't valid UTF-8. Nil for anything with a NUL byte, which text files don't have.
    static func decode(_ data: Data) -> (text: String, encoding: FileEncoding)? {
        for bom in boms where data.starts(with: bom.bytes) {
            guard let text = String(data: data.dropFirst(bom.bytes.count), encoding: bom.encoding) else { return nil }
            return (text, FileEncoding(encoding: bom.encoding, hasBOM: true))
        }
        guard !data.contains(0) else { return nil }
        for encoding in [String.Encoding.utf8, .windowsCP1252, .isoLatin1] {
            if let text = String(data: data, encoding: encoding) { return (text, FileEncoding(encoding: encoding)) }
        }
        return nil
    }

    /// The bytes to save, in the file's own encoding. Text it can't hold (an emoji typed into a
    /// Windows-1252 file) is saved as UTF-8 instead, and the encoding returned says so.
    static func encode(_ text: String, as fileEncoding: FileEncoding) -> (data: Data, encoding: FileEncoding) {
        if let body = text.data(using: fileEncoding.encoding, allowLossyConversion: false) {
            let bom = fileEncoding.hasBOM ? boms.first { $0.encoding == fileEncoding.encoding }?.bytes ?? [] : []
            return (Data(bom) + body, fileEncoding)
        }
        return (Data(text.utf8), .utf8)
    }

    /// Writes a copy beside the file and swaps it in, so a failed save can't leave the file
    /// half written. If the sandbox refuses that (it grants access to the file, not its
    /// folder), it writes in place, which isn't atomic. Any other failure, like a full disk
    /// while writing the copy, leaves the file alone.
    static func write(_ data: Data, to url: URL) throws {
        let target = url.resolvingSymlinksInPath()
        let fileManager = FileManager.default
        // A new file (from the save panel) has nothing to protect.
        guard fileManager.fileExists(atPath: target.path) else {
            try data.write(to: target)
            return
        }
        do {
            let directory = try fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                appropriateFor: target, create: true)
            defer { try? fileManager.removeItem(at: directory) }
            let copy = directory.appendingPathComponent(target.lastPathComponent)
            try data.write(to: copy)
            _ = try fileManager.replaceItemAt(target, withItemAt: copy)
        } catch where isPermissionError(error) {
            try data.write(to: target)
        }
    }

    static func isPermissionError(_ error: Error) -> Bool {
        let error = error as NSError
        switch (error.domain, error.code) {
        case (NSCocoaErrorDomain, CocoaError.fileWriteNoPermission.rawValue),
             (NSCocoaErrorDomain, CocoaError.fileReadNoPermission.rawValue),
             (NSPOSIXErrorDomain, Int(EPERM)), (NSPOSIXErrorDomain, Int(EACCES)):
            return true
        default:
            return (error.userInfo[NSUnderlyingErrorKey] as? Error).map(isPermissionError) ?? false
        }
    }

    /// The highlighting language a file's extension names, or nil to detect it from the text
    /// (`.txt` files often hold JSON or code pasted from somewhere).
    static func language(forExtension ext: String) -> String? {
        switch ext.lowercased() {
        case "sh", "bash", "zsh", "command": return "bash"
        case "c", "h": return "c"
        case "cpp", "cc", "cxx", "hpp", "hh", "hxx", "mm": return "cpp"
        case "css": return "css"
        case "diff", "patch": return "diff"
        case "graphql", "gql": return "graphql"
        case "go": return "go"
        case "html", "htm", "xml", "svg", "plist", "xhtml": return "xml"
        case "java": return "java"
        case "js", "jsx", "mjs", "cjs": return "javascript"
        case "json", "jsonc", "json5", "geojson": return "json"
        case "kt", "kts": return "kotlin"
        case "less": return "less"
        case "md", "markdown", "mdx": return "markdown"
        case "pl", "pm": return "perl"
        case "php": return "php"
        case "py", "pyw": return "python"
        case "rb", "rake", "gemspec": return "ruby"
        case "rs": return "rust"
        case "scss": return "scss"
        case "sql": return "sql"
        case "swift": return "swift"
        case "ts", "tsx", "mts", "cts": return "typescript"
        case "yaml", "yml": return "yaml"
        default: return nil
        }
    }
}
